import AppKit
import MorseContext
import MorseCore
import MorseDictation
import MorseKeys

/// Dictation's keys: what they do, and whether they can be heard.
extension AppModel {
    /// What to do, in a few words, for the popover.
    var howTo: String {
        dictationEnabled ? keys.howTo { $0.label } : "Dictation is off."
    }

    /// Recording a shortcut temporarily disables global keys, including Escape.
    /// Keep the original key available until it finishes the current take.
    var shortcutEditorBusy: Bool {
        AppDefaults.launch == .companion || doing.visible || (phase != .loading && switchingBusy) || trigger.isListening
    }

    func keysChanged(from old: KeyBindings, to new: KeyBindings) {
        useDictationKeys()
        // Choosing a lone modifier: it's only heard with Accessibility. macOS
        // shows nothing if it's already allowed. Never asked at launch, nor for
        // the snapshot run's made-up keys.
        if dictationEnabled, new.needsAccessibility, !old.needsAccessibility, AppDefaults.launch.acceptsInput {
            if !Inserter.isAllowed(prompt: false) { openAccessibility() }
        }
        refreshKeyFeedback()
    }

    /// The dictation keys macOS hears: none while dictation is off, without erasing the saved ones.
    var activeKeys: KeyBindings { dictationEnabled ? keys : KeyBindings(one: nil) }

    func dictationAvailabilityChanged() {
        if !dictationEnabled && phase == .listening { dictation.cancel() }
        useDictationKeys()
        refreshKeyFeedback()
    }

    func refreshKeyFeedback() {
        if case .keyNeedsAccessibility = currentProblem { dismissProblem() }
        keyAccess.reset()
        checkKeyAccess()
        if phase == .idle, AppDefaults.launch != .companion { status = "Ready. \(howTo)" }
        showPill()
    }

    /// Why `action` can't have a new shortcut, in a few words for under its field: it's the
    /// do-it key, or macOS's. Nil when it's free.
    func refusal(for action: Action) -> (Shortcut) -> String? {
        { [weak self] shortcut in
            guard let self else { return nil }
            if shortcut == doing.shortcut { return "That’s the do-it key." }
            if SystemShortcuts.enabled().contains(shortcut) { return "macOS already uses \(shortcut.label)." }
            return nil
        }
    }

    func useKeys() {
        useDictationKeys()
        doing.useKey()
        showPill()
    }

    func useDictationKeys() {
        guard !trigger.isListening else { return }
        let active = activeKeys
        trigger = Trigger(active.layout)
        keyMonitor.use(active, for: .dictate)
    }

    /// The active hold shortcut for setup and menu hints.
    var holdKey: String? { activeKeys.holdKey?.label }

    var listeningStatus: String {
        trigger.isHandsFree ? "Listening hands-free. Tap again to finish, Esc to cancel." : "Listening…"
    }

    /// A key event or time passing, and whether it was a dictation key (nil: Esc, the pill, a
    /// pause or the clock, which go to the take under way). The trigger decides; then Morse
    /// does what it says.
    func handle(_ event: Trigger.Event, for action: Action? = nil) {
        guard AppDefaults.launch.acceptsInput else { return }
        if case .down = event, action != nil, !dictationEnabled { return }
        // A queued Esc from a previous take must never reach a new Live session.
        if event == .escape, doing.call != nil { return }
        // A reply uses the mic without dismissing the task. Esc still belongs to the assistant.
        if event == .escape, doing.holdsEscape {
            doing.escape()
            if !doing.session.phase.isRunning && trigger.isListening { dictation.cancel() }
            return
        }
        if doing.visible && !chatOpen {
            switch event {
            case .down, .up, .interrupted, .mouseDown, .tick: break
            case .escape: return doing.escape()
            default: return
            }
        }
        let listening = phase == .listening || trigger.isListening
        if event == .click, !listening, !dictationEnabled { return }
        let handsFree = trigger.isHandsFree
        // A lone modifier might be a chord. Read just the PID on press, then use
        // the same app snapshot for the activation check and the recording.
        let idle = trigger.state == .idle
        lazy var front = FrontApp.current()
        let commands = trigger.handle(
            event, at: ProcessInfo.processInfo.systemUptime,
            frontPID: idle ? NSWorkspace.shared.frontmostApplication?.processIdentifier : front?.pid)
        // A modifier down may still be the start of a capital letter or ⌘Return.
        if doing.visible && !chatOpen {
            guard commands.contains(.listen) else { return schedule() }
            doing.yield()
        }
        if event != .sound(loud: true) && event != .sound(loud: false) {
            let line = "\(event) → \(commands)"
            log.debug("key \(line, privacy: .public)")
        }
        for command in commands {
            switch command {
            case .listen:
                listen(front: front)
            case .finish: dictation.finish(trimQuiet: handsFree)
            case .discard: dictation.cancel()
            }
        }
        if phase == .listening {
            status = listeningStatus
        }
        keyMonitor.catchEscape(trigger.isListening)
        schedule()
        // Hands-free starts and stops while the phase stays "listening".
        showPill()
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
            handle(handsFree ? .sound(loud: dictation.loudness(lastSeconds: 1) > Audio.quiet) : .tick)
        }
    }

    /// A lone-modifier key without Accessibility is never heard, and macOS gives no sign,
    /// so the pill says so, with Allow… (macOS's dialog if it was never shown, else the
    /// page). Checked at launch, when the keys
    /// change and once a second; it only speaks when the answer changes, so ✕ sticks.
    func checkKeyAccess() {
        guard AppDefaults.launch.acceptsInput else { return }
        guard phase == .idle || phase == .problem else { return }
        let lone = activeKeys.loneKey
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
