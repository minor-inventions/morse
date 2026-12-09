import Foundation
import MorseCore
import MorseInsert
import MorseKeys

/// The dictation keys: what they are, what they do, and whether they can be heard.
extension AppModel {
    /// What to do, in a few words, for the popover.
    var howTo: String { keys.howTo { $0.label } }

    func useKeys() {
        cancel()
        timer?.cancel()
        keyMonitor.catchEscape(false)
        trigger = Trigger(keys.layout)
        keyMonitor.use(keys)
        if phase == .idle { status = "Ready. \(howTo)" }
        showPill()  // The hint names the key.
    }

    /// The key to hold, as Home's empty line names it: "⌥Space".
    var holdKey: String? { keys.holdKey?.label }

    /// A key event or time passing: let the trigger decide, then do what it says.
    func handle(_ event: Trigger.Event) {
        // While the assistant answers, the key, a click, Esc or the wake word stops it.
        if phase == .looking || phase == .answering {
            switch event {
            case .down, .click, .escape, .wake: stopAnswer()
            default: break
            }
            return
        }
        let handsFree = trigger.isHandsFree
        let commands = trigger.handle(event, at: ProcessInfo.processInfo.systemUptime)
        if event != .sound(loud: true) && event != .sound(loud: false) {
            let line = "\(event) → \(commands)"
            log.debug("key \(line, privacy: .public)")
        }
        for command in commands {
            switch command {
            case .listen: listen()
            case .finish: finish(trimQuiet: handsFree)
            case .discard: cancel()
            }
        }
        if phase == .listening {
            status = trigger.isHandsFree ? "Listening hands-free. Tap again to finish, Esc to cancel." : "Listening…"
        }
        // The assistant key borrowed the trigger: hand it back once it's done listening.
        if asking, trigger.state == .idle {
            asking = false
            trigger = Trigger(keys.layout)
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
            handle(handsFree ? .sound(loud: recorder.loudness(lastSeconds: 1) > Audio.quiet) : .tick)
        }
    }

    /// A lone-modifier key without Accessibility is never heard, and macOS gives no sign,
    /// so the pill says so, with Allow… (no dialog). Checked at launch, when the keys
    /// change and once a second; it only speaks when the answer changes, so ✕ sticks.
    func checkKeyAccess() {
        guard phase == .idle || phase == .problem else { return }
        let lone = keys.loneKey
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
