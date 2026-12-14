import AVFoundation
import AppKit
import MorseAgent
import MorseAudio
import MorseCore
import MorseWake

/// The assistant's conversation (docs/adr/0040-a-conversation-keeps-a-few-turns-in-memory-liste.md):
/// a question asked within one breath of the last answer carries the conversation so far.
/// After each answer the follow-up window opens for `FollowUp.window` seconds: with the wake
/// word on, speech that starts in it is the next question, no phrase needed; with it off, the
/// mic stays closed and the assistant's key continues the conversation (call 5). It ends when
/// the window passes, on a closer ("thanks"), a `[[pass]]`, a new front app, a dictation, Esc
/// or a problem. Only counts and reasons go to the log.
extension AppModel {
    /// The question's place in the open conversation, or in a new one.
    func joinConversation() -> Conversation.Turn {
        let now = ProcessInfo.processInfo.systemUptime
        if let why = conversation?.over(at: now) { endConversation(why) }
        var open = conversation ?? Conversation(at: now)
        let turn = open.beginTurn()
        if conversation == nil { bargeInCount = BargeInCount() }
        conversation = open
        return turn
    }

    /// The answer played to the end: listen for more.
    func openWindow() {
        guard let open = conversation else { return }
        closeWindow()
        if guidance.pinned {
            stopCanceller()
            return showGuidance()
        }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let listener = wakeListener?.isListening == true ? wakeListener : nil
        waitingForMore = listener != nil
        showPill()
        let opened = ProcessInfo.processInfo.systemUptime
        var window = FollowUp(opened: opened, userLevel: open.userLevel, background: listener?.background ?? 0)
        followUp = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled, phase == .idle || phase == .problem else { return }
                let now = ProcessInfo.processInfo.systemUptime
                // The user moved on to another app.
                if NSWorkspace.shared.frontmostApplication?.processIdentifier != front {
                    return endConversation(.frontApp)
                }
                guard let listener else {
                    if now - opened >= FollowUp.window { endConversation(.windowPassed) }
                    continue
                }
                let level = listener.loudness(last: 0.1)
                pill.level(Pill.level(level) * 0.6)
                switch window.heard(loudness: level, at: now) {
                case .start(let at): return followedUp(since: now - at)
                case .expire: return endConversation(.windowPassed)
                case nil: continue
                }
            }
        }
    }

    /// The window is over, but not the conversation: a question is being asked.
    func closeWindow() {
        followUp?.cancel()
        followUp = nil
        guard waitingForMore else { return }
        waitingForMore = false
        showPill()
    }

    /// Speech started in the window `ago` seconds back: it's the next question, recorded from
    /// just before it began. No tone: the user is already talking (call 3).
    func followedUp(since ago: Double) {
        let back = AVAudioTime.hostTime(forSeconds: ago + FollowUp.reachBack)
        let now = mach_absolute_time()
        closeWindow()
        pendingFollowUp = now > back ? now - back : 0
        log.debug("conversation: follow-up heard")
        handle(.wake)
        if phase != .listening { pendingFollowUp = nil }
    }

    /// For `wakeSource()`: a follow-up records from the listener from where speech began, and
    /// ends when Smart Turn hears it finished, as a woken question does.
    func followUpSource(_ listener: WakeListener) -> (any AudioSource)? {
        guard let from = pendingFollowUp else { return nil }
        pendingFollowUp = nil
        watchEnding(background: listener.background)
        return listener.handOff(from: from)
    }

    /// How loud the user was asking, for the next window's check (`FollowUp.margin`).
    func noteUserLevel(_ samples: [Float]) {
        guard conversation != nil else { return }
        conversation?.userLevel = FollowUp.level(of: samples)
    }

    /// A short turn about the conversation itself: "thanks" ends it, "mm-hmm" isn't a
    /// question. True when the turn was handled here and nothing is asked.
    func handledInConversation(_ question: String) -> Bool {
        guard let open = conversation, open.exchangeCount > 0, let kind = Closers.kind(question) else { return false }
        phase = .idle
        switch kind {
        case .closer:
            endConversation(.closer)
            status = "Ready. \(howTo)"
        case .backchannel:
            // A kind only.
            log.info("conversation: backchannel, nothing asked")
            openWindow()
        }
        return true
    }

    /// Answers stopped by the key or the wake word keep the conversation and what's on the
    /// board; the question that follows joins it.
    var keepsPictures: Bool { conversation != nil }

    /// Over: forgotten, and the board and page leave as they would after a lone answer.
    func endConversation(_ why: Conversation.End) {
        closeWindow()
        resetGuidance()
        guard let open = conversation else { return }
        conversation = nil
        playing = []
        stopCanceller()
        board?.release()
        page?.release()
        // A reason and a count only.
        let bargeIns = bargeInCount.summary
        log.info(
            "conversation: ended (\(why.rawValue, privacy: .public)) after \(open.exchangeCount, privacy: .public) exchanges; barge-in \(bargeIns, privacy: .public)"
        )
    }
}
