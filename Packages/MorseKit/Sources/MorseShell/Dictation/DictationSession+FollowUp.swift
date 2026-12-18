import MorseContext
import MorseDictation
import MorseSpeech

extension DictationSession {
    struct Previous {
        let app: FrontApp
        let start: DictationCursor
        let text: String
        let take: Int
        let expires = ContinuousClock.now.advanced(by: .seconds(45))
    }

    public func forgetPrevious() {
        previous = nil
        expiry?.cancel()
        expiry = nil
    }

    private func remember(_ text: String, at start: DictationCursor, app: FrontApp, take: Int) {
        guard text.utf16.count <= 4096 else { return }
        previous = Previous(app: app, start: start, text: text, take: take)
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            self?.forgetPrevious()
        }
    }

    struct Delivery {
        let result: PasteTarget.Decision
        let text: String
        var spelling: FollowUp.Spelling?
    }

    func deliver(
        _ text: String, job: ReleasedTake, target: PasteTarget, cursor: DictationCursor?, intent: FollowUp.Intent?
    )
        -> Delivery
    {
        let last = previous
        forgetPrevious()
        guard !job.privacy.secret, let app = job.front, let pid = app.pid,
            Place(app) != .terminal,
            case .paste(_, false) = target.decision(frontPID: FrontApp.current()?.pid, allowed: true)
        else { return Delivery(result: Inserter.paste(text, target: target), text: text) }

        var action = FollowUp.Action.insert(prefix: "", body: text)
        if let last, last.app == app, last.take + 1 == job.id, last.expires > .now {
            let verified = cursor?.follows(last.start, text: last.text, app: app) == true
            action = FollowUp.plan(previous: last.text, spoken: text, intent: intent, verified: verified)
            guard !job.privacy.refresh() else { return Delivery(result: .discard(.privatePasteStopped), text: text) }
        }

        switch action {
        case .insert(let prefix, let body):
            let result = Inserter.paste(prefix + body, target: target)
            if case .paste(_, false) = result, let cursor {
                remember(prefix + body, at: cursor, app: app, take: job.id)
            }
            return Delivery(result: result, text: body)
        case .copy(let revised):
            return copyRevision(revised)
        case .replace(let edit):
            guard let cursor, let last, Inserter.isAllowed(prompt: false) else { return copyRevision(edit.text) }
            let replaced = cursor.replace(last.text, with: edit.text, app: app)
            guard !job.privacy.refresh() else { return Delivery(result: .discard(.privatePasteStopped), text: text) }
            guard replaced else { return copyRevision(edit.text) }
            Inserter.copy(edit.text)
            remember(edit.text, at: last.start, app: app, take: job.id)
            return Delivery(result: .paste(pid, concealed: false), text: edit.text, spelling: edit.spelling)
        }
    }

    private func copyRevision(_ text: String) -> Delivery {
        Delivery(result: Inserter.copy(text) ? .copyForLater : .copyFailed, text: text)
    }
}
