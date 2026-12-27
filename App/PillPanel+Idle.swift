import AppKit
import MorseShell

/// Morse at rest in the notch's tab: asleep after a while without input or when the screen
/// locks, awake at the next input (docs/design/pill-motion.md, "In the notch").
extension PillPanel {
    /// Starts watching for sleep. Returns the screen-lock observers to keep.
    func watchIdle() -> [NSObjectProtocol] {
        #if DEBUG
            // `MORSE_IDLE_SLEEP=8`: asleep after 8 seconds, to see it without waiting.
            if let after = ProcessInfo.processInfo.environment["MORSE_IDLE_SLEEP"].flatMap(TimeInterval.init) {
                model.idle.sleepAfter = after
            }
        #endif
        watchSleep()
        // The idle Morse sleeps while the screen is locked. Names only: nothing else is read.
        let locks = DistributedNotificationCenter.default()
        return [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)].map { name, on in
            locks.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenLocked(on) }
            }
        }
    }

    /// The idle Morse's eyes follow a pointer near its tab. A move is input, so it wakes it;
    /// anything else that looks again only aims the eyes.
    func aimEyes(_ mouse: CGPoint, head: CGPoint?, moved: Bool) {
        guard moved || !model.idle.asleep else { return }
        changeIdle { idle in
            guard let head else { return idle.look(at: nil, head: .zero) }
            return idle.look(at: mouse, head: head)
        }
    }

    var reduceMotion: Bool {
        #if DEBUG
            if let reduceOverride { return reduceOverride }
        #endif
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Changes the idle Morse, and only tells the view when what it draws changed.
    func changeIdle(_ change: (inout IdleMorse) -> Bool) {
        var idle = model.idle
        let reduced = reduceMotion
        let changed = change(&idle) || idle.reduceMotion != reduced
        idle.reduceMotion = reduced
        if changed { model.idle = idle }
    }

    private func screenLocked(_ on: Bool) {
        changeIdle { $0.lock(on, at: ProcessInfo.processInfo.systemUptime) }
        watchSleep()
    }

    /// Asleep after `IdleMorse.Tuning.sleepAfter` without input: one look when that time could
    /// be up, and four a second while asleep, to wake at the first input. Only how long since
    /// the last input, of any kind, is read; never what it was.
    private func watchSleep() {
        idleCheck?.cancel()
        idleCheck = Task { [weak self] in
            while !Task.isCancelled {
                guard let wait = self?.checkIdle() else { return }
                do { try await Task.sleep(for: .seconds(wait)) } catch { return }
            }
        }
    }

    private func checkIdle() -> TimeInterval {
        let any = CGEventType(rawValue: ~0) ?? .null
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
        changeIdle { $0.check(idleFor: idle, at: ProcessInfo.processInfo.systemUptime) }
        return model.idle.nextCheck(idleFor: idle)
    }
}
