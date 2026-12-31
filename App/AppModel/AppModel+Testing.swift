import AppKit
import MorseKeys
import MorseShell

/// Hooks for `MORSE_SNAPSHOTS` and `just live-test`. Debug builds (and the live-test
/// build) only.
extension AppModel {
    #if DEBUG || LIVE_TEST
        /// `just live-test` launches Morse with MORSE_LIVE_TEST=1 and, before each
        /// dictation, names a recording to play in place of the mic ("path|gain"), so
        /// everything from `Recorder.stop()` to the paste runs without anyone talking.
        /// Debug builds (and `just live-test-release`'s) only, and only when launched that way.
        func watchLiveTest() {
            guard ProcessInfo.processInfo.environment["MORSE_LIVE_TEST"] == "1" else { return }
            log.notice("live test: recordings may stand in for the mic")
            DistributedNotificationCenter.default().addObserver(
                forName: .init("fyi.savi.morse.live-test.feed"), object: nil, queue: .main
            ) { [weak self] note in
                let feed = note.object as? String
                MainActor.assumeIsolated { self?.liveTestAudio.receive(feed) }
            }
        }
    #endif

    #if DEBUG
        /// `just run MORSE_TEST_REOPEN=1`: reopen once, as a permission change can need,
        /// to check Morse comes back. The copy it opens has no such setting, so it stays.
        func testReopen() {
            let mode = ProcessInfo.processInfo.environment["MORSE_TEST_REOPEN"]
            if mode == "setup" {
                log.notice("test: reopening from Accessibility setup")
                reopenWhenIdle(resumeSetup: true)
                return
            }
            guard mode == "1" else { return }
            log.notice("test: reopening")
            reopenWhenIdle()
        }

        /// For `MORSE_SNAPSHOTS`: show a pill state with a made-up level, and the panel to capture.
        func snapshotPill(_ shown: Pill, level: Double) -> NSWindow {
            pill.show(shown)
            for step in 0..<7 { pill.level(level * [0.3, 0.7, 1, 0.75, 0.45, 0.8, 0.4][step]) }
            return pill.window
        }

        /// For `MORSE_SNAPSHOTS`: back to showing what Morse is really doing.
        func snapshotPillDone() { showPill() }
        func snapshotHover(_ on: Bool) { pill.hover(on) }
    #endif

    #if DEBUG
        func showForSnapshot(recent: RecentDictations, totals: DailyTotals = DailyTotals()) {
            self.history.recent = recent
            self.history.totals = totals
        }
    #endif
}
