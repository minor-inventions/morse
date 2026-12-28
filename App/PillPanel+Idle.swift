import AppKit
import MorseAgentWaiting
import MorseShell

/// Morse at rest beside the camera: asleep after a while without input or when the screen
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
        watchLateHours()
        // The idle Morse sleeps while the screen is locked. Names only: nothing else is read.
        let locks = DistributedNotificationCenter.default()
        return [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)].map { name, on in
            locks.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenLocked(on) }
            }
        }
    }

    /// The idle Morse's eyes follow a pointer near it. A move is input, so it wakes it;
    /// anything else that looks again only aims the eyes.
    func aimEyes(_ mouse: CGPoint, head: CGPoint?, moved: Bool) {
        guard moved || !model.idle.asleep else { return }
        // Motion preferences and late hours have their own notifications.
        let next = model.idle.updating { idle in
            idle.look(at: head == nil ? nil : mouse, head: head ?? .zero)
        }
        if let next { model.idle = next }
    }

    /// The coding agents waiting changed (docs/design/pill-motion.md, "Something's waiting"):
    /// the hover list, the orange dot, and the one glance owed when something arrives while
    /// nothing waited. Nothing here keeps time; the eyes play the glance when they can.
    func showAgents(_ waiting: Waiting, arrived: Waiting.Arrival?) {
        let rows = waiting.rows, waited = model.waiting
        if model.agents != rows { model.agents = rows }
        if model.moreAgents != waiting.hidden { model.moreAgents = waiting.hidden }
        let spoken = waiting.isEmpty ? "" : waiting.spoken
        if model.agentsSpoken != spoken { model.agentsSpoken = spoken }
        let arrival = arrived.map { $0.item.state == .needsYou ? IdleMorse.Arrival.needsYou : .done }
        changeIdle { $0.agents.update(waiting: !waiting.isEmpty, arrived: arrival) }
        // The first to wait brings the face out and the last to clear lets it go. The hover
        // list's height, and with it what takes clicks, follows the list.
        if model.atTop, model.stage.hovering || model.waiting != waited { refit() }
    }

    var reduceMotion: Bool {
        #if DEBUG
            if let reduceOverride { return reduceOverride }
        #endif
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func changeIdle(_ change: (inout IdleMorse) -> Void) {
        let next = model.idle.updating { idle in
            change(&idle)
            idle.reduceMotion = reduceMotion
            idle.lateNight = SpecialDays.shared.lateNight
        }
        if let next { model.idle = next }
    }

    /// The sleepy lid from 23:00 to 05:00: `SpecialDays` says when the hour passes, twice a day.
    private func watchLateHours() {
        withObservationTracking {
            _ = SpecialDays.shared.lateNight
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.changeIdle { _ in }
                self?.watchLateHours()
            }
        }
        changeIdle { _ in }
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
