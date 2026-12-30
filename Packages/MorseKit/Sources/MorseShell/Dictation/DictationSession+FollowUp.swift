import MorseContext
import MorseDictation
import MorseMacPaste
import MorseText

extension DictationSession {
    struct Previous {
        let app: FrontApp
        let start: DictationCursor?
        let text: String
        var take: Int
        let original: String?
        let expires = ContinuousClock.now.advanced(by: .seconds(45))
    }

    public func forgetPrevious() {
        previous = nil
        expiry?.cancel()
        expiry = nil
        typedFix?.cancel()
        typedFix = nil
    }

    private func remember(_ text: String, at start: DictationCursor?, app: FrontApp, take: Int, original: String? = nil)
    {
        guard text.utf16.count <= 4096 else { return }
        previous = Previous(app: app, start: start, text: text, take: take, original: original)
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            self?.forgetPrevious()
        }
    }

    /// Looks at the text just pasted, and nothing else in the field, until the next take or for half a minute.
    /// A name the user fixes there by hand is offered for the Dictionary, never saved unasked.
    func watchForTypedFix(
        in pasted: String, every pause: Duration = .seconds(3), look: @escaping @MainActor () -> String?
    ) {
        typedFix?.cancel()
        typedFix = Task { [weak self] in
            var seen: FollowUp.Spelling?
            for _ in 0..<10 {
                do { try await Task.sleep(for: pause) } catch { return }
                guard let self, host?.suggestedSpelling == nil else { return }
                let fix = look().flatMap { FollowUp.typedFix(pasted: pasted, now: $0) }
                // Twice the same: the user is done typing it.
                if let fix, fix == seen {
                    host?.suggestSpelling(fix)
                    return
                }
                seen = fix
            }
        }
    }

    /// Only the currently offered change may be saved. Dismissing the
    /// suggestion, switching apps or entering a private field cancels it.
    func rememberSpelling(_ job: ReleasedTake) {
        guard let last = previous, last.app == job.front, last.take + 1 == job.id,
            last.expires > .now, FrontApp.current()?.pid == last.app.pid,
            !job.privacy.refresh(), let fix = host?.suggestedSpelling
        else {
            return showResult(status: "No recent spelling to save.")
        }
        let outcome = try? words.learn(heard: fix.heard, written: fix.written, replacing: fix.heard)
        let message: String
        let saved: Bool
        switch outcome {
        case .spelling:
            message = "Saved in Dictionary."
            saved = true
        case .unchanged:
            message = "Already in Dictionary."
            saved = true
        case .overridden:
            message = "Edit this spelling in Dictionary."
            saved = false
        case .invalid, nil:
            message = "Couldn’t save this spelling."
            saved = false
        }
        if saved { host?.suggestSpelling(nil) }
        previous?.take = job.id
        showResult(status: message, landed: saved)
    }

    func revisionRequest(_ intent: FollowUp.Intent?, spoken: String) -> String? {
        switch intent {
        case .request(let request): return request
        case .reschedule:
            guard let intent, let previous, FollowUp.correction(previous: previous.text, intent: intent) == nil else {
                return nil
            }
            return LocalRevision.request(spoken)
        default: return nil
        }
    }

    func revise(_ request: String, job: ReleasedTake) async -> String? {
        guard let last = previous, last.app == job.front, last.take + 1 == job.id,
            last.expires > .now, FrontApp.current()?.pid == last.app.pid, !job.privacy.refresh()
        else { return nil }
        let result = try? await LocalRevision.revise(
            last.text, request: request, in: Place(last.app), engine: cleanup.revisionEngine)
        guard isCurrent(job), previous?.take == last.take, last.expires > .now,
            FrontApp.current()?.pid == last.app.pid, !job.privacy.refresh()
        else { return nil }
        return result
    }

    struct Delivery {
        let result: PasteTarget.Decision
        let text: String
        var spelling: FollowUp.Spelling?
        var revision = false
    }

    func deliver(
        _ text: String, job: ReleasedTake, target: PasteTarget, cursor: DictationCursor?, intent: FollowUp.Intent?,
        original: String?
    )
        -> Delivery
    {
        let last = previous
        let frontPID = FrontApp.current()?.pid
        if let intent, intent.editsPrevious {
            guard !job.privacy.secret, let last, last.app == job.front, last.take + 1 == job.id,
                last.expires > .now, frontPID == last.app.pid
            else {
                return Delivery(result: .discard(.editFailed), text: text)
            }
            guard let revised = FollowUp.correction(previous: last.text, intent: intent)?.text else {
                // Allow a more specific correction without extending the original expiry.
                previous?.take = job.id
                return Delivery(result: .discard(.replacementFailed), text: text)
            }
            guard case .paste(_, false) = target.decision(frontPID: last.app.pid, allowed: true) else {
                forgetPrevious()
                return copyRevision(revised)
            }
        }
        forgetPrevious()
        guard !job.privacy.secret, let app = job.front, let pid = app.pid,
            Place(app) != .terminal,
            case .paste(_, false) = target.decision(frontPID: frontPID, allowed: true)
        else { return Delivery(result: Inserter.paste(text, target: target), text: text) }

        var action = FollowUp.Action.insert(prefix: "", body: text)
        if case .revision(let revised) = intent { action = .copy(revised) }
        if let last, last.app == app, last.take + 1 == job.id, last.expires > .now {
            let verified = last.start.map { cursor?.follows($0, text: last.text, app: app) == true } ?? false
            action = FollowUp.plan(previous: last.text, spoken: text, intent: intent, verified: verified)
            guard !job.privacy.refresh() else { return Delivery(result: .discard(.privatePasteStopped), text: text) }
        }

        switch action {
        case .insert(var prefix, var body):
            // A paragraph the user asked for stays one.
            var original = original
            if prefix != "\n\n",
                let before = job.trace.measure("cursor", { cursor?.textBefore(CursorJoin.reach) })
            {
                let join = CursorJoin(after: before, body, space: prefix)
                (prefix, body) = (join.prefix, join.body)
                original = original.map { CursorJoin(after: before, $0).body }
            }
            let result = Inserter.paste(prefix + body, target: target)
            // T3 can expose only a web area. Keep the last take for clipboard-only edits.
            if case .paste(_, false) = result, cursor != nil || app.bundleID == "com.t3tools.t3code" {
                remember(prefix + body, at: cursor, app: app, take: job.id, original: original.map { prefix + $0 })
                if let cursor {
                    let pasted = prefix + body
                    // Room for a longer spelling.
                    watchForTypedFix(in: pasted) { cursor.textAfter(pasted.utf16.count + 40, app: app) }
                }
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
            remember(
                edit.text, at: last.start, app: app, take: job.id,
                original: edit.text == last.original ? nil : last.text)
            return Delivery(result: .paste(pid, concealed: false), text: edit.text, spelling: edit.spelling)
        }
    }

    private func copyRevision(_ text: String) -> Delivery {
        Delivery(result: Inserter.copy(text) ? .copyForLater : .copyFailed, text: text, revision: true)
    }
}
