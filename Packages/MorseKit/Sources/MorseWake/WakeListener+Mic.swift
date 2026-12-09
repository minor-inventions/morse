import AVFoundation
import MorseAudio
import MorseCore

/// Which mic the wake word listens through, and the watchdog that reopens a dead one.
extension WakeListener {
    /// The last `seconds` of what the listener heard were all silence to the last bit, as a
    /// mic that delivers but carries nothing sounds (a shared engine reading the wrong
    /// channel). False until that much has been heard.
    public func heardOnlyZeros(for seconds: Double) -> Bool {
        lock.withLock {
            var covered = 0.0
            for entry in recent.reversed() {
                guard entry.level < 1e-6 else { return false }
                covered += entry.seconds
                if covered >= seconds - 1e-6 { return true }
            }
            return false
        }
    }

    /// Listens through `source` from now on (nil: the usual mic), closing the one in use.
    /// Not while a dictation records from the listener: false then, and nothing changes. If
    /// `source` won't start, the usual mic opens again and this returns false.
    @discardableResult public func use(_ source: (any AudioSource)?) -> Bool {
        let started = ContinuousClock.now
        let to = source == nil ? "the usual mic" : "a shared engine"
        var skipped = "the listener is off"
        let old: (any AudioSource)?? = lock.withLock {
            if handOff != nil { skipped = "a recording has the mic" }
            if chosen === source { skipped = "already in use" }
            guard wanted, handOff == nil, chosen !== source else { return nil }
            swapping = true
            chosen = source
            defer { mic = nil }
            format = nil
            buffer.clear()
            return .some(mic)
        }
        guard let old else {
            log.info("wake word: kept the mic, not \(to, privacy: .public) (\(skipped, privacy: .public))")
            return false
        }
        // Outside the lock, as in `stop()`. Stopping a voice-processing engine can take most
        // of a second; `swapping` keeps the watchdog from opening a mic in the gap.
        old?.stop()
        var result = "opened"
        let opened: Bool = lock.withLock {
            defer { swapping = false }
            guard wanted, mic == nil else {
                result = "the listener was turned off"
                return false
            }
            if (try? openMic()) != nil { return true }
            chosen = nil
            result = (try? openMic()) == nil ? "failed, and so did the usual mic" : "failed, back on the usual mic"
            return false
        }
        queue.async { [self] in restDetector() }
        let took = started.duration(to: .now).milliseconds
        // A destination, a result and a time only.
        log.info(
            "wake word: switched to \(to, privacy: .public): \(result, privacy: .public) in \(took, privacy: .public) ms"
        )
        return opened
    }

    /// The audio engine stops without a word when the input device changes (AirPods
    /// connecting, a USB mic unplugged). No audio for 3 s while listening: open it again.
    func startWatchdog() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in self?.checkMic() }
        lock.withLock {
            watchdog?.cancel()
            watchdog = timer
        }
        timer.resume()
    }

    func checkMic() {
        var why = MicHealth.closed
        let stale: (any AudioSource)?? = lock.withLock {
            guard wanted, handOff == nil, !swapping else { return nil }
            let now = mach_absolute_time()
            if mic != nil {
                guard
                    let health = MicHealth.check(
                        sinceChunk: AVAudioTime.seconds(forHostTime: now - lastHeard),
                        sinceSound: AVAudioTime.seconds(forHostTime: now - lastSound))
                else { return nil }
                why = health
            }
            defer { mic = nil }
            buffer.clear()
            return .some(mic)
        }
        guard let stale else { return }
        // Outside the lock, as in `stop()`.
        stale?.stop()
        let reopened: Bool = lock.withLock {
            guard wanted, mic == nil else { return false }
            do {
                try openMic()
                return true
            } catch {
                log.error("wake word: mic didn't reopen: \(error.localizedDescription, privacy: .public)")
                return false  // tried again in a second
            }
        }
        if reopened {
            let line = why == .closed ? "no mic was open, opened one" : "\(why.rawValue) for 3 s, reopened the mic"
            log.info("wake word: \(line, privacy: .public)")
            restDetector()
        }
    }
}
