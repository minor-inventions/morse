import Foundation

extension AgentSession {
    /// Drive only. A review is already waiting for explicit approval.
    public func pointerMoved() {
        guard let id = runningID, acceptsCorrections, !isPaused, pendingReview == nil else { return }
        quietUntil = clock.now + .milliseconds(650)
        guard pointer != .waiting, let motion = replies?.moved() else { return }
        quiet?.cancel()
        quiet = Task { [weak self, clock] in
            while let deadline = self?.quietUntil, clock.now < deadline {
                do { try await clock.sleep(for: deadline - clock.now) } catch { return }
            }
            guard !Task.isCancelled, let self, runningID == id else { return }
            if isPaused {
                pointer = nil
            } else {
                pointer = .checking
                phase = .thinking("Checking screen")
            }
            motion.resume()
        }
        tick?.cancel()
        clearWait()
        pointer = .waiting
        phase = .acting("Waiting for pointer")
    }

    /// The user clicked or typed while Morse was acting: they have the Mac back.
    public func takeOver() {
        guard phase.isRunning else { return }
        replies?.takeOver()
        stop("You took over")
    }

    /// Intercept only replies bound to a running computer task. Nil leaves ordinary routing alone.
    public func interrupt(_ text: String, to id: UUID) -> Bool? {
        guard runningID == id, let replies, acceptsCorrections || replies.isWorkflow else { return nil }
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if pointer != nil, command == "stop" || command == "cancel" {
            stop()
            return true
        }
        if let pause {
            switch command {
            case "resume":
                self.pause = nil
                chatProgress = nil
                phase = .thinking("Resuming")
                pause.resume()
            case "stop", "cancel": stop()
            case "status", "status?", "what's left", "what's left?", "what’s left", "what’s left?":
                chatProgress = .caption("Paused · \(replies.summary) Type resume or stop.")
            case "pause": break
            default: return false
            }
            return true
        }
        guard command == "pause" else { return nil }
        guard let pause = replies.pause() else { return false }
        self.pause = pause
        tick?.cancel()
        reviewWait?.timer.cancel()
        reviewWait = nil
        clearWait()
        said = nil
        chatProgress = .caption("Paused · Type “what’s left?”, resume or stop.")
        phase = .acting("Paused")
        return true
    }

    /// False if the task finished or was replaced. Keep the draft in that case.
    public func reply(_ text: String, to id: UUID) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, runningID == id, let replies else { return false }
        if let handled = interrupt(text, to: id) { return handled }
        guard acceptsCorrections else {
            stop("Stopped. Send your correction as a new request.")
            return false
        }
        guard replies.submit(text) else { return false }
        tick?.cancel()
        reviewWait?.timer.cancel()
        reviewWait = nil
        clearWait()
        chatProgress = nil
        said = nil
        phase = .thinking(text)
        return true
    }
}
