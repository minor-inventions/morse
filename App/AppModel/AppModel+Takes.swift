import Foundation
import MorseContext
import MorseCore
import MorseModels
import MorsePipeline

extension AppModel {
    /// On release the mic slot can be reused. Nothing that finishes a dictation
    /// may read the next recording's context, route, timing or privacy flags.
    @MainActor
    final class ReleasedTake {
        let id: Int
        let trace = Trace()
        let start: Route.Start
        let front: FrontApp?
        let passwordField: Bool
        private(set) var secureAtRelease: Bool
        let lookup: Task<PreparedContext, Never>?
        let edges: SpokenEdges?
        let nothingSaid: Bool
        let endedByVoice: Bool
        private let cleanupChoice: (String?, String, String)?
        private(set) var withheldCleanup = false

        init(_ model: AppModel, endedByVoice: Bool) {
            id = model.take
            start = model.start
            front = model.frontApp
            passwordField = model.passwordField
            secureAtRelease = model.privateAtStart || model.secureInput || SecureInput.isSecret(front: model.frontApp)
            self.endedByVoice = endedByVoice
            lookup = model.preparedContext
            edges = model.spokenEdges
            nothingSaid = model.dictationEnd.map { $0.lastSpeech == nil } ?? false
            let settings = model.cleanup
            cleanupChoice = settings.enabled ? (settings.provider?.id, settings.model, settings.address) : nil
        }

        func maySend(_ settings: CleanupSettings) -> Bool {
            guard !isSecret(), settings.enabled, let cleanupChoice,
                cleanupChoice == (settings.provider?.id, settings.model, settings.address)
            else {
                withheldCleanup = true
                return false
            }
            return true
        }

        /// A positive check sticks, even if secure input ends while we wait.
        func isSecret() -> Bool {
            if SecureInput.isSecret(front: front) { secureAtRelease = true }
            return passwordField || secureAtRelease
        }
    }

    struct Recording: Sendable {
        let take: ReleasedTake
        let samples: [Float]
        let interrupted: Bool
        let trial: PauseDictation?
        let transcript: Task<String?, Never>?
        let after: AfterPhrase?
    }

    func processNext() {
        guard let recording = takes.next() else { return }
        slowCleanup?.cancel()
        cleaningWith = nil
        processingTask = Task {
            let job = recording.take
            if recording.interrupted {
                await recoverInterrupted(recording.samples, job: job)
            } else {
                await transcribe(recording)
            }
            processingTask = nil
            takes.remove(job.id)
            if Task.isCancelled, takes.isEmpty { showResult(status: "Cancelled. \(howTo)") }
            processNext()
        }
    }

    func isCurrent(_ job: ReleasedTake) -> Bool {
        !Task.isCancelled && takes.processing == job.id && processingTask?.isCancelled == false
    }

    /// An older completion can't change the listening pill, the timer, or an
    /// assistant turn. Keep a notice until the mic and final pipeline are free.
    func showResult(problem: Problem? = nil, status: String = "", landed: Bool = false) {
        if let problem { pendingProblem = problem }
        guard takes.recording == nil, !takes.hasWaiting else { return }
        if let problem = pendingProblem {
            pendingProblem = nil
            return fail(problem)
        }
        if landed { pill.landed() }
        phase = .idle
        self.status = status
    }
}

/// Check again at the provider boundary. Local recognition can take time,
/// and a slow cleanup can start a backup request after the first one.
private struct TakeCleanup: Cleanup {
    let provider: any Cleanup
    let allowed: @MainActor @Sendable () -> Bool

    var name: String { provider.name }
    var allowsBackup: Bool { provider.allowsBackup }

    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        guard await allowed(), !Task.isCancelled else { throw CancellationError() }
        return try await provider.clean(text, firstText: firstText)
    }
}

extension AppModel {
    func cleanupForTake(_ job: ReleasedTake) -> (any Cleanup)? {
        guard job.maySend(cleanup), let provider = cleanup.forDictation else { return nil }
        return TakeCleanup(provider: provider) { [weak self] in
            guard let self, isCurrent(job) else { return false }
            return job.maySend(cleanup)
        }
    }
}
