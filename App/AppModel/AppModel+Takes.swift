import Foundation
import MorseContext
import MorseCore
import MorseModels
import MorsePipeline
import MorseShell

extension TakePrivacy {
    @discardableResult
    func refresh(field: Bool = true) -> Bool {
        check(
            current: FrontApp.current(), passwordField: field && !secret && FocusedField.isPassword(),
            secureInput: SecureInput.isSecret(front:))
    }
}

extension AppModel {
    /// On release the mic slot can be reused. Nothing that finishes a dictation
    /// may read the next recording's context, route, timing or privacy flags.
    @MainActor
    final class ReleasedTake {
        let id: Int
        let trace = Trace()
        let start: Route.Start
        let assistantRevision: Int
        let privacy: TakePrivacy
        var front: FrontApp? { privacy.front }
        let lookup: Task<PreparedContext, Never>?
        let edges: SpokenEdges?
        let nothingSaid: Bool
        let endedByVoice: Bool
        private let cleanupChoice: (ProviderItem?, String, String)?
        private let credential: Int
        private(set) var withheldCleanup = false

        init(_ model: AppModel, endedByVoice: Bool) {
            id = model.take
            start = model.start
            assistantRevision = model.assistant.selectionRevision
            privacy = model.privacy
            self.endedByVoice = endedByVoice
            lookup = model.preparedContext
            edges = model.spokenEdges
            nothingSaid = model.dictationEnd.map { $0.lastSpeech == nil } ?? false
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
        let trial: PauseDictation?
        let transcript: Task<String?, Never>?
        let after: AfterPhrase?
    }

    func processNext() {
        guard let recording = takes.next() else { return }
        slowCleanup?.cancel()
        cleaningWith = nil
        Task {
            let job = recording.take
            if recording.interrupted {
                await recoverInterrupted(recording.samples, job: job)
            } else {
                await transcribe(recording)
            }
            takes.remove(job.id)
            prepareQuestionIfNeeded()
            processNext()
        }
    }

    func isCurrent(_ job: ReleasedTake) -> Bool {
        !Task.isCancelled && takes.processing == job.id
    }

    /// An older completion can't change the listening pill, the timer, or an
    /// assistant turn. Keep a notice until the mic and final pipeline are free.
    func showResult(problem: Problem? = nil, status: String = "", landed: Bool = false) {
        if let notice = takes.notice(problem: problem, landed: landed) { return fail(notice) }
        guard takes.recording == nil, !takes.hasWaiting else { return }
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
        guard job.maySend(cleanup) else { return nil }
        let allowed: @MainActor @Sendable () -> Bool = { [weak self] in
            guard let self, isCurrent(job) else { return false }
            job.privacy.refresh()
            return job.maySend(cleanup)
        }
        return TakeCleanup(provider: cleanup.makeCleanup(allowed: allowed), allowed: allowed)
    }
}

extension AppModel {
    /// Escape, silence and failed takes must release the detached read and its result.
    func discardLook() {
        if screen != nil { guidance.stopScrolling() }
        screen?.cancel()
        screen = nil
    }

    /// Changing the destination ends the old conversation, including any speculative
    /// request and captured window. A released question also checks its original choice.
    func assistantSelectionChanged() {
        let listening = phase == .listening && start.asks
        let answering = phase == .looking || phase == .answering
        if listening {
            cancel()
        } else if answering {
            stopAnswer(ending: true)
        } else {
            dropSpeculation()
            endConversation(.escape)
        }
        discardLook()
        if listening || answering, let issue = assistant.accountIssue {
            status = issue.localizedDescription
            say(status)
        }
    }
}
