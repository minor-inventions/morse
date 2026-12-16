import AppKit
import MorseContext
import MorseCore
import MorseInsert
import MorseKeys

/// The keys: dictation's and the assistant's, what each does, and whether they can be heard
/// (docs/adr/0037-the-wake-word-is-the-assistant-s-and-each-action.md).
extension AppModel {
    /// What to do, in a few words, for the popover.
    var howTo: String {
        if dictationEnabled { return keys.howTo { $0.label } }
        if let key = heardAskKeys.tapKey { return "Tap \(key.label) to ask." }
        if let key = heardAskKeys.holdKey { return "Hold \(key.label) to ask." }
        return assistant.isOn ? "Dictation is off." : "Dictation and Assistant are off."
    }

    /// The assistant's keys at launch. The first time, ⌥⇧Space, or none when dictation
    /// already uses it, saved so it never changes under the user.
    static func loadAskKeys(dictation: KeyBindings) -> KeyBindings {
        let defaults = AppDefaults.shared
        guard defaults.data(forKey: askKeysKey) != nil else {
            let keys = KeyBindings.askDefault(dictation: dictation)
            keys.save(to: defaults, key: askKeysKey)
            return keys
        }
        return KeyBindings.load(from: defaults, key: askKeysKey, default: .ask)
    }

    /// Recording a shortcut temporarily disables global keys, including Escape.
    /// Keep the original key available until it finishes the current take.
    var shortcutEditorBusy: Bool { control.visible || (phase != .loading && switchingBusy) || trigger.isListening }

    func keysChanged(from old: KeyBindings, to new: KeyBindings, for action: Action) {
        if action == .dictate { useDictationKeys() }
        useAskKeys()
        // Choosing a lone modifier: it's only heard with Accessibility. macOS
        // shows nothing if it's already allowed. Never asked at launch, nor for
        // the snapshot run's made-up keys.
        if listeningKeys.enabled(action), new.needsAccessibility, !old.needsAccessibility, !AppDefaults.snapshotting {
            // Said, so the pill's Allow… opens the page rather than the dialog again.
            AppDefaults.shared.set(true, forKey: Self.askedForAccessibilityKey)
            _ = Inserter.isAllowed(prompt: true)
        }
        refreshKeyFeedback()
    }

    var listeningKeys: ListeningKeys {
        ListeningKeys(dictation: keys, ask: askKeys, dictationOn: dictationEnabled, assistantOn: assistant.isOn)
    }

    var heardAskKeys: KeyBindings { listeningKeys.ask }

    /// Leave a question in progress alone. If it began with the dictation key,
    /// release that key only when the original press has ended.
    func dictationAvailabilityChanged() {
        if !dictationEnabled && phase == .listening && !start.asks { cancel() }
        useDictationKeys()
        useAskKeys()
        refreshKeyFeedback()
    }

    func refreshKeyFeedback() {
        if case .keyNeedsAccessibility = currentProblem { dismissProblem() }
        keyAccess.reset()
        checkKeyAccess()
        if phase == .idle { status = "Ready. \(howTo)" }
        showPill()
    }

    /// Why `action` can't have a new shortcut, in a few words for under its field: it's the
    /// other action's, or macOS's (ADR 0037). Nil when it's free.
    func refusal(for action: Action) -> (Shortcut) -> String? {
        { [weak self] shortcut in
            guard let self else { return nil }
            if shortcut == control.shortcut { return "That’s the Control Mac key." }
            let keys: [Action: KeyBindings] = [.dictate: keys, .ask: askKeys]
            return switch KeyClash.check(shortcut, for: action, keys: keys, system: SystemShortcuts.enabled()) {
            case .other(.dictate): "That's the dictation key."
            case .other(.ask): "That's the assistant key."
            case .system: "macOS already uses \(shortcut.label)."
            case nil: nil
            }
        }
    }

    func useKeys() {
        useDictationKeys()
        useAskKeys()
        control.useKey()
        showPill()
    }

    func useDictationKeys() {
        guard taking != .dictate || !dictateTrigger.isListening else { return }
        let active = listeningKeys.dictation
        dictateTrigger = Trigger(active.layout)
        keyMonitor.use(active, for: .dictate)
    }

    /// The original key still finishes a question switched to dictation. If the
    /// assistant loses access meanwhile, release that shortcut in dictationEnded.
    func useAskKeys() {
        guard taking != .ask || !askTrigger.isListening else { return }
        askTrigger = Trigger(heardAskKeys.layout)
        keyMonitor.use(heardAskKeys, for: .ask)
    }

    /// The active hold shortcut for setup and menu hints.
    var holdKey: String? { listeningKeys.dictation.holdKey?.label }

    /// A key event or time passing, and whose key it was (nil: Esc, the pill, a pause or the
    /// clock, which go to the take under way). The action's trigger decides; then Morse does
    /// what it says.
    func handle(_ event: Trigger.Event, for action: Action? = nil, endedByVoice: Bool = false) {
        if case .down = event, let action, !listeningKeys.enabled(action) { return }
        if event == .wake && !assistant.isOn { return }
        if control.visible {
            switch event {
            case .down, .up, .interrupted, .mouseDown, .tick: break
            case .escape: return control.close()
            default: return
            }
        }
        // While the assistant answers, a key, a click or Esc stops it. A key then listens for
        // the next question, a click waits for one, and Esc ends the conversation (ADR 0040).
        // A local notice plays while idle. A click there still starts dictation.
        if event == .escape, phase == .idle, guidance.panel.visible {
            return stopAnswer(ending: true)
        }
        let answering = phase == .looking || phase == .answering
        if answering || (phase == .idle && activeAnswer != nil) {
            switch event {
            case .down, .wake: stopAnswer()
            case .click:
                stopAnswer()
                guidance.guide?.retry()
                if answering { return openWindow() }
            case .escape: return stopAnswer(ending: true)
            default: return  // Leave Escape with the active playback.
            }
            guard phase == .idle else { return }
        }
        let listening = phase == .listening || trigger.isListening
        let action = action ?? (event == .wake ? .ask : event == .click && !listening ? .dictate : taking)
        if event == .click, !listening, !dictationEnabled { return }
        if action != taking {
            // The other action's key while a take listens: the take becomes the other kind.
            // Pressed again once it has switched, it ends a hands-free take like a tap of the
            // key that started it.
            if listening {
                guard case .down = event else { return }
                if (action == .ask) != start.asks { return switchTake(to: action) }
                return handle(.click)
            }
            trigger.reset()
            taking = action
        }
        let handsFree = trigger.isHandsFree
        // A lone modifier might be a chord. Read just the PID on press, then use
        // the same app snapshot for the activation check and the recording.
        let idle = trigger.state == .idle
        lazy var front = FrontApp.current()
        let commands = trigger.handle(
            event, at: ProcessInfo.processInfo.systemUptime,
            frontPID: idle ? NSWorkspace.shared.frontmostApplication?.processIdentifier : front?.pid)
        // A modifier down may still be the start of a capital letter or ⌘Return.
        let leavingControl = control.visible
        if leavingControl {
            guard commands.contains(.listen) else { return schedule() }
            // The new take owns the mic. dictationEnded restarts the wake listener.
            control.close(resumeWake: false)
        }
        if event != .sound(loud: true) && event != .sound(loud: false) {
            let line = "\(action) \(event) → \(commands)"
            log.debug("key \(line, privacy: .public)")
        }
        for command in commands {
            switch command {
            case .listen:
                listen(front: front)
                if leavingControl, phase != .listening { useWakeWord(asking: false) }
            case .finish: finish(trimQuiet: handsFree, endedByVoice: endedByVoice)
            case .discard: cancel()
            }
        }
        if phase == .listening {
            // A pill click also enters hands-free. Only a real key release
            // can arm the stop phrase, never a hold, a click or a switch.
            if case .up = event, !handsFree, case .handsFree = trigger.state {
                startTrial(tapped: true)
            } else if event == .tick, case .holding = trigger.state {
                startTrial(tapped: false)
            }
            status = trigger.isHandsFree ? "Listening hands-free. Tap again to finish, Esc to cancel." : "Listening…"
            prepareQuestionIfNeeded()
        }
        keyMonitor.catchEscape(trigger.isListening || guidance.panel.visible)
        schedule()
        // Hands-free starts and stops while the phase stays "listening".
        showPill()
    }

    /// The other action's key while listening: what's being said becomes the other kind
    /// (dictation or a question) and keeps going until it ends the way it started. Decided at
    /// the end like any take, so it costs nothing but the press (ADR 0037).
    func switchTake(to action: Action) {
        let asks = action == .ask
        guard asks != start.asks, listeningKeys.enabled(action) else { return }
        switched = true
        discardTrial()
        start = asks ? (woke != nil ? .wake : .assistantKey) : .dictationKey
        log.debug("key: take switched to \(action.rawValue, privacy: .public)")
        if asks {
            if turn == nil { turn = TurnTimeline() }
            // A private switch still counts when preparation has to wait.
            if !takes.canPrepareQuestion { privacy.refresh() }
            prepareQuestionIfNeeded()
        } else {
            privacy.refresh()
            dropSpeculation()
            askPointer.cancel()
            discardLook()
            preparedToAnswer = false
            endConversation(.dictation)
            // Tapped dictation ends on a tap, as always; a woken one keeps the 2 s pause.
            if woke == nil { stopWatchingEnding() }
        }
        if assistant.spokenQuestionsOnly {
            // Only the dictation may use names from the project or the screen.
            ahead = nil
            preparedContext?.cancel()
            prepareWords(frontApp)
        }
        announceStart()
        showPill()
    }

    /// A question asked hands-free with the key ends when Smart Turn hears it finished, like a
    /// woken one; tapping again still ends it at once (ADR 0037).
    func prepareQuestionIfNeeded() {
        guard start.asks, takes.canPrepareQuestion else { return }
        prepareToAnswer()
        guard start == .assistantKey, trigger.isHandsFree, dictationEnd == nil else { return }
        watchEnding(background: 0)
    }

    /// Wakes the trigger at its deadline, and once a second while hands-free
    /// to tell it whether anyone's talking.
    func schedule() {
        timer?.cancel()
        timer = nil
        guard trigger.deadline != nil else { return }
        let handsFree = trigger.isHandsFree
        let wait = handsFree ? 1.0 : max(0, trigger.deadline! - ProcessInfo.processInfo.systemUptime)
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            handle(handsFree ? .sound(loud: recorder.loudness(lastSeconds: 1) > Audio.quiet) : .tick)
        }
    }

    /// A lone-modifier key without Accessibility is never heard, and macOS gives no sign,
    /// so the pill says so, with Allow… (macOS's dialog if it was never shown, else the
    /// page). Checked at launch, when the keys
    /// change and once a second; it only speaks when the answer changes, so ✕ sticks.
    func checkKeyAccess() {
        guard phase == .idle || phase == .problem else { return }
        let lone = listeningKeys.dictation.loneKey ?? heardAskKeys.loneKey
        let allowed = lone == nil || Inserter.isAllowed(prompt: false)
        // Not over another problem: it's said once that one is dealt with.
        if !allowed && phase != .idle { return }
        switch keyAccess.check(needed: lone != nil, allowed: allowed) {
        case .lost:
            fail(.keyNeedsAccessibility(lone?.label ?? ""))
        case .granted:
            keyMonitor.rewatch()
            if case .keyNeedsAccessibility = currentProblem { dismissProblem() }
        case nil:
            break
        }
    }
}
