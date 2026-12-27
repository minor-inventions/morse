import Foundation
import MorseCore

extension AgentSession {
    @MainActor final class ReviewWait {
        private let clock: any Sleeper
        private let deadline: ContinuousClock.Instant
        let timer: Task<Void, any Error>
        var approved = false
        var active: Bool { clock.now < deadline }

        init(clock: any Sleeper) {
            self.clock = clock
            deadline = clock.now + SendReview.lifetime
            timer = Task { [deadline] in try await clock.sleep(for: deadline - clock.now) }
        }

        func wait() async -> Bool {
            await withTaskCancellationHandler {
                _ = await timer.result
            } onCancel: { [timer] in
                timer.cancel()
            }
            return approved && active
        }
    }

    func requestApproval(_ review: SendReview, for question: Confirmation, clock: any Sleeper) async -> Bool {
        var step = Countdown(target: "Send", remaining: 0, place: question.place, app: question.app)
        step.review = review
        let wait = ReviewWait(clock: clock)
        reviewWait = wait
        phase = .confirming(step)
        let allowed = await wait.wait()
        guard reviewWait === wait else { return false }
        reviewWait = nil
        guard pendingReview?.id == review.id, !Task.isCancelled else { return false }
        guard allowed else {
            stop("Draft left unsent")
            return false
        }
        phase = .acting("Checking draft…")
        return true
    }

    public var pendingReview: SendReview? {
        guard case .confirming(let step) = phase else { return nil }
        return step.review
    }

    /// Bind the first keystroke or the start of recognition to this question, not just its run.
    public var replyID: UUID? { pendingReview?.id ?? runningID }

    @discardableResult
    public func approve(_ id: UUID) -> Bool {
        guard pendingReview?.id == id, let reviewWait, reviewWait.active, !reviewWait.approved else { return false }
        reviewWait.approved = true
        reviewWait.timer.cancel()
        return true
    }

    public enum Answer: Equatable { case handled, correction, stale }

    public func answerReview(_ text: String, to id: UUID) -> Answer {
        guard pendingReview?.id == id else { return .stale }
        if SendReview.approves(text) { return approve(id) ? .handled : .stale }
        let answer = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if ["stop", "cancel", "no", "don't send", "don’t send", "keep draft", "never mind"].contains(answer) {
            escape()
            return .handled
        }
        if ["yes", "yeah", "ok", "okay", "sure"].contains(answer) { return .handled }
        return .correction
    }
}

#if DEBUG
    extension AgentSession {
        /// The snapshot uses real reply bindings but has no planner, executor or destination.
        public func previewApproval() async -> Bool {
            let review = SendReview.example
            return await requestApproval(
                review, for: .init(target: "Send", source: "rules", app: review.draft.app),
                clock: RealSleeper())
        }
    }
#endif
