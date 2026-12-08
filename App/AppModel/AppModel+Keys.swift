import Foundation
import MorseCore
import MorseInsert
import MorseKeys

/// The dictation keys and the paste-last key: what they are, what they do, and whether
/// they can be heard.
extension AppModel {
    /// What to do, in a few words, for the popover.
    var howTo: String {
        let active = keys.active
        if let one = active[.main] {
            return "Hold \(one.label) and talk, or tap it to talk hands-free."
        }
        let hold = active[.hold].map { "Hold \($0.label) and talk" }
        let tap = active[.tap].map { "tap \($0.label) to talk hands-free" }
        let both = [hold, tap].compactMap(\.self).joined(separator: ", or ")
        return both.isEmpty ? "Set a dictation key in Settings." : both.prefix(1).uppercased() + both.dropFirst() + "."
    }

    func useKeys() {
        cancel()
        timer?.cancel()
        keyMonitor.catchEscape(false)
        trigger = Trigger(keys.layout)
        keyMonitor.use(keys)
        usePasteLastKey()
        if phase == .idle { status = "Ready. \(howTo)" }
        showPill()  // The hint names the key.
    }

    /// The same key as dictation would do both: dictation wins.
    func usePasteLastKey() {
        keyMonitor.usePasteLast(keys.active.values.contains { $0 == pasteLastKey } ? nil : pasteLastKey)
    }

    /// The key to hold, as Home's empty line names it: "⌥Space".
    var holdKey: String? { (keys.active[.hold] ?? keys.active[.main])?.label }

    /// A key event or time passing: let the trigger decide, then do what it says.
    func handle(_ event: Trigger.Event) {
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
