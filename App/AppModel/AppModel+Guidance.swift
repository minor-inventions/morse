import AppKit
import MorseAgent
import MorseContext
import MorseCore
import MorseModels
import MorseOverlay
import MorsePipeline
import MorseShell
import MorseVoice
import MorseWake

private extension ScreenReader.Observation {
    var stepEvidence: Walkthrough.Evidence {
        var observed = screen
        observed.elements = observedElements
        return Walkthrough.Evidence(observed)
    }
}

extension AppModel {
    /// A normal answer offers controls only for the usual follow-up window.
    /// Only using them can keep the session open, without extending the mic window.
    func offerGuidance(_ question: String, answer: AssistantTurn.Answer, look: ScreenReader.Observation?) {
        guard let conversation else { return }
        let seen = look?.screen
        let session = guidance
        guard !answer.text.isEmpty, answer.delivered else {
            if session.guide?.checking == true { session.notice = "Audio unavailable" }
            session.guide?.retry()
            return
        }
        session.notice = nil
        if session.guide?.checking == true {
            session.guide?.heard(answer.text, cues: answer.cues, evidence: look?.stepEvidence)
        } else if session.guide == nil || session.guide?.state == .offered {
            session.guide = nil
            if answer.cues.contains(.guide), let window = look?.window, window.isCurrent {
                session.window = window
                session.guide = Walkthrough(goal: question, firstStep: answer.text, evidence: look?.stepEvidence)
            }
        }
        if session.guide?.finished == false, look != nil { marks?.hold() }
        session.frame = seen?.window
        session.revision = assistant.selectionRevision
        if answer.cues.contains(.handoff) || (session.brief != nil && session.guide == nil) {
            let earlier = conversation.exchanges.dropLast().suffix(2).map { entry in
                var speech = MarkedSentences()
                let words = (speech.add(entry.answer) + speech.finish()).map(\.text).joined(separator: " ")
                return entry.question + "\n" + words
            }
            session.brief = (earlier + [question, answer.text]).joined(separator: "\n\n")
        }
        if !session.pinned { showGuidance() }
    }

    func showGuidance() {
        let session = guidance
        let usePage = page?.opened == true
        let state = GuidancePanel.State(
            guide: session.guide, page: usePage ? page?.currentStep : board?.currentStep,
            count: (usePage ? page?.steps.count : board?.stepCount) ?? 0, review: session.brief != nil,
            message: session.notice)
        session.stopWatching()
        session.panel.show(state, over: session.frame, avoiding: marks?.shown.first?.rect) { [weak self] in
            self?.guideAction($0)
        }
        guard state.hasControls else {
            if session.pinned { endConversation(.windowPassed) }
            return
        }
        keyMonitor.catchEscape(true)
        guard session.pinned else { return }
        let watching = session.watchPointer { [weak self] in self?.requestCheck(.click) }
        if !watching, session.guide?.armed == true {
            session.guide?.retry()
            session.notice = "Click unavailable"
            return showGuidance()
        }
        session.watching = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, let self, self.validateGuidance() else { return }
            }
        }
    }

    func acceptsCheck(_ speaker: Speaker, _ turn: Conversation.Turn) -> Bool {
        self.speaker === speaker && conversation?.id == turn.conversationID
            && guidance.guide?.checking == true && validateGuidance()
    }

    /// The timer protects a running check. Recheck synchronously on delivery too,
    /// since focus may change between the last tick and the final sentence.
    func validateGuidance() -> Bool {
        guard let open = conversation else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        if guidance.guide?.finished == true, now - open.active >= FollowUp.window {
            endConversation(.windowPassed)
            return false
        }
        if let end = open.over(at: now) {
            if guidance.guide?.checking == true { stopAnswer() }
            endConversation(end)
            return false
        }
        if assistant.selectionRevision != guidance.revision || passwordShowing() {
            if guidance.guide?.checking == true { stopAnswer(ending: true) } else { endConversation(.failed) }
            return false
        }
        if guidance.guide?.state != .paused, guidance.window?.isCurrent != true {
            if guidance.guide?.checking == true {
                stopAnswer()
                stopCanceller()
            }
            pauseGuidance()
            return false
        }
        return true
    }

    private func guideAction(_ action: GuidancePanel.Action) {
        guard guidance.panel.visible, conversation != nil else { return }
        if action == .end { return stopAnswer(ending: true) }
        guard phase == .idle else { return }
        let session = guidance
        switch action {
        case .end: return
        case .review:
            guard let brief = session.brief else { return }
            stopAnswer(ending: true)
            return openCodingReview(brief)
        case .check: return requestCheck(.button)
        case .resume: return requestCheck(.continueHere)
        case .arm: guard session.guide?.arm() == true else { return }
        case .cancel: session.guide?.retry()
        case .start: session.guide?.start()
        case .back, .next:
            let delta = action == .back ? -1 : 1
            if let index = page?.currentStep, page?.opened == true {
                page?.revisit(index + delta)
            } else if let index = board?.currentStep {
                board?.revisit(index + delta)
            }
        }
        if session.window == nil { session.window = ScreenReader.currentWindow(frontApp) }
        session.pinned = true
        closeWindow()
        stopCanceller()
        showGuidance()
    }

    /// Never follow the user into another window. An explicit Continue Here binds
    /// the next request to that window after a new privacy check.
    private func pauseGuidance() {
        guard let state = guidance.guide?.state, state == .waiting || state == .armed || state == .checking else {
            return endConversation(.frontApp)
        }
        guidance.guide?.pause()
        marks?.clear()
        board?.clear()
        page?.clear()
        conversation?.board = nil
        conversation?.page = false
        guidance.frame = nil
        showGuidance()
    }

    private func requestCheck(_ source: Walkthrough.Request) {
        guard let open = conversation, guidance.pinned, phase == .idle, activeAnswer == nil, takes.isEmpty else {
            return
        }
        if let why = open.over(at: ProcessInfo.processInfo.systemUptime) { return endConversation(why) }
        guard assistant.isOn, !assistant.spokenQuestionsOnly, assistant.selectionRevision == guidance.revision,
            let front = FrontApp.current()
        else { return endConversation(.failed) }
        privacy = TakePrivacy(front: front)
        guard !passwordShowing() else { return endConversation(.failed) }
        if source == .continueHere { guidance.window = ScreenReader.currentWindow(front) }
        guard guidance.window?.isCurrent == true else { return pauseGuidance() }
        guard guidance.guide?.request(source) == true else { return }
        guidance.stopPointer()
        guidance.panel.show(.init(guide: guidance.guide), over: guidance.frame, avoiding: marks?.shown.first?.rect) {
            [weak self] action in
            if action == .end { self?.stopAnswer(ending: true) }
        }
        closeWindow()
        dropSpeculation()
        frontName = front.name
        frontBundleID = front.bundleID
        screen = nil
        turn = nil
        released = .now
        ask("Check step \(guidance.guide?.step ?? 1).", checking: true)
    }

    /// Run after the asynchronous look and before constructing a provider request.
    /// No fresh evidence means no model call and no claim of progress.
    func prepareCheck(_ seen: Screen?) -> Bool {
        guard guidance.guide?.checking == true, guidance.revision == assistant.selectionRevision else {
            stopAnswer(ending: true)
            return false
        }
        let current = guidance.window?.isCurrent == true
        if current, let seen, let earlier = guidance.guide?.evidence, Walkthrough.Evidence(seen).changed(from: earlier)
        {
            return true
        }
        activeAnswer = nil
        phase = .idle
        answerEnded()
        stopCanceller()
        if current {
            guidance.notice = seen == nil ? "Window unavailable" : "No visible change"
            guidance.guide?.retry()
            status = guidance.notice ?? "Check again."
            showGuidance()
        } else {
            guidance.notice = nil
            status = "Walkthrough paused"
            pauseGuidance()
        }
        return false
    }

    /// The user spoke again. A new app starts a fresh conversation unless they explicitly
    /// continued there. A click waiting to settle can never race the next question.
    func interruptGuidance() {
        guidance.hide()
        if guidance.guide?.state == .paused || guidance.window?.isCurrent == false {
            endConversation(.frontApp)
        } else {
            guidance.guide?.retry()
        }
    }

    func resetGuidance() {
        let visible = guidance.panel.visible
        guidance.hide()
        if guidance.guide != nil { marks?.clear() }
        if guidance.pinned {
            board?.clear()
            page?.clear()
        }
        guidance = GuidanceSession()
        if visible, phase == .idle { keyMonitor.catchEscape(false) }
    }
}
