import Foundation
import MorseAudio
import MorseContext
import MorseCore
import MorseDictation
import MorseModels

extension TakePrivacy {
    @discardableResult
    func refresh(field: Bool = true) -> Bool {
        check(
            current: FrontApp.current(), passwordField: field && !secret && FocusedField.isPassword(),
            secureInput: SecureInput.isSecret(front:))
    }
}

extension DictationSession {
    /// A take's context, timing and privacy flags as they were on release: what
    /// finishes a dictation reads these, never the model's live ones.
    @MainActor
    final class ReleasedTake {
        let id: Int
        let trace = Trace()
        let released = Date()
        let epoch: Int?
        var result: VisualDiagnostics.Code = .cancelled
        var pasteReason: VisualDiagnostics.Code?
        var cleanupFailed = false
        var backup = false
        var speechID = "other"
        let practice: SetupDraft?
        let chat: Chat.Draft.Recording?
        let privacy: TakePrivacy
        var front: FrontApp? { privacy.front }
        let lookup: Task<PreparedContext, Never>?
        private let cleanupChoice: (ProviderItem?, String, String)?
        private let credential: Int
        private(set) var withheldCleanup = false

        init(_ model: DictationSession) {
            epoch = model.diagnostics?.epoch
            id = model.takes.lastID
            chat = model.chatTake
            practice = model.practiceTake
            privacy = model.privacy
            lookup = model.preparedContext
            let settings = model.cleanup
            cleanupChoice = settings.enabled ? (settings.source, settings.model, settings.address) : nil
            credential = settings.credentialRevision
        }

        // A plan limit changes the credential revision itself. Keep its notice
        // while the destination is still the same, never on a replacement account.
        func sameDestination(_ settings: CleanupSettings) -> Bool {
            guard settings.enabled, let cleanupChoice else { return false }
            return cleanupChoice == (settings.source, settings.model, settings.address)
        }

        func matchesCleanup(_ settings: CleanupSettings) -> Bool {
            sameDestination(settings) && credential == settings.credentialRevision
        }

        func maySend(_ settings: CleanupSettings) -> Bool {
            guard !privacy.secret, matchesCleanup(settings) else {
                withheldCleanup = true
                return false
            }
            return true
        }
    }

    struct Recording: Sendable {
        let take: ReleasedTake
        let samples: [Float]
        let interrupted: Bool
        let levels: TakeLevels?
    }

    func processNext() {
        guard let recording = takes.next() else { return }
        clearCleanupNotice()
        processingTask = Task {
            let job = recording.take
            if recording.interrupted {
                job.result = .interrupted
                await recoverInterrupted(recording.samples, job: job)
            } else {
                await transcribe(recording)
            }
            if takes.remove(job.id) { processingTask = nil }
            await diagnose(recording)
        }
    }

    func isCurrent(_ job: ReleasedTake) -> Bool {
        !Task.isCancelled && takes.processing == job.id
    }

}

/// Check again at the provider boundary. Local recognition can take time,
/// and a slow cleanup can start a backup request after the first one.
private struct TakeCleanup: Cleanup {
    let provider: any Cleanup
    let warmup: CleanupWarmup
    let allowed: @MainActor @Sendable () -> Bool

    var name: String { provider.name }
    var allowsBackup: Bool { provider.allowsBackup }

    func preparedForCleanup(sleeper: any Sleeper) async throws -> Self {
        await warmup.stop()
        return Self(
            provider: try await provider.preparedForCleanup(sleeper: sleeper), warmup: warmup, allowed: allowed)
    }

    func clean(_ text: String, firstText: @escaping @Sendable () -> Void) async throws -> String {
        guard await allowed(), !Task.isCancelled else { throw CancellationError() }
        return try await provider.clean(text, firstText: firstText)
    }
}

extension DictationSession {
    /// On key-down, once the mic is starting: only for a take `cleanupForTake` could send.
    @discardableResult
    func warmCleanup() -> Task<Void, Never>? {
        if privacy.secret || practiceTake != nil || chatTake?.skipsCleanup == true { return nil }
        return cleanupWarmup.start(cleanup)
    }

    func cleanupForTake(_ job: ReleasedTake) -> (any Cleanup)? {
        // A correction is between the user and the running planner.
        if job.practice != nil || job.chat?.skipsCleanup == true { return nil }
        guard job.maySend(cleanup) else { return nil }
        let allowed: @MainActor @Sendable () -> Bool = { [weak self] in
            guard let self, isCurrent(job) else { return false }
            job.privacy.refresh()
            return job.maySend(cleanup)
        }
        return TakeCleanup(
            provider: cleanup.makeCleanup(allowed: allowed), warmup: cleanupWarmup, allowed: allowed)
    }
}
