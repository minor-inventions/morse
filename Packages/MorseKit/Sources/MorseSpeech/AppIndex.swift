import MorseModelCore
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
    /// Nil while there's no model to search with, or search is off. A new number each time it's back.
    public var run: Int? { state == .idle ? nil : revision }
    private let prepare: @Sendable (@escaping Progress) async throws -> Void
    private var revision = 0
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
            revision += 1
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

    /// A command can outlive the index, even across a quick off/on while MLX is working.
    public func search(_ score: @Sendable () async throws -> [Float]) async throws -> [Float] {
        let current = revision
        try await waitUntilReady()
        guard revision == current else { throw CleanupError.localUnavailable }
        let scores = try await score()
        guard revision == current else { throw CleanupError.localUnavailable }
        return scores
    }

    /// A cancelled command stops waiting without cancelling other searches' preparation.
    public func waitUntilReady() async throws {
        retry()
        if let job { try await waitForSharedModelWork(job) }
        guard state == .ready else { throw CleanupError.localUnavailable }
    }
}
