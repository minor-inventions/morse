import AVFoundation
import Foundation
import MorseCore
import Testing

@testable import MorseAudio

/// TRIAL ONLY (reverted before merge): the real-time version this PR replaces, as a control.
@Suite struct RecorderTrialOldTests {
    /// A 48 kHz tone `seconds` long: the end of what was said.
    func tone(_ seconds: Double) -> [Float] {
        (0..<Int(seconds * 48_000)).map { Float(sin(Double($0) / 7)) * 0.1 }
    }

    /// Runs blocking work (sleeps, `Recorder.stop()`'s wait) on a thread of its own,
    /// not the shared task threads other tests' timers need. Like the app's audio queue.
    func offTheTaskThreads<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            Thread { continuation.resume(with: Result { try work() }) }.start()
        }
    }

    @Test("TRIAL old real-time tail test")
    func oldRealTimeTail() async throws {
        let recorder = Recorder()
        let tone = tone(0.95)
        // 0.95 s: the last 50 ms are in a chunk that isn't handed over until 1.0 s.
        // A plain sleep: Task.sleep may oversleep past 1.0 s and hide the bug.
        let heard = try await offTheTaskThreads {
            try recorder.start(from: PlayedAudio(tone))
            usleep(955_000)  // timing-ok: oversleeping only hides the bug, never fails the test
            return recorder.stop()
        }
        let wanted = Int(0.95 * Double(Audio.sampleRate))
        #expect(heard.count >= wanted - 16)  // the converter's last millisecond at most
        // The very end of the tone is there, not silence.
        let end = Array(heard[(wanted - 480)..<(wanted - 16)])
        #expect(Audio.loudness(end) > 0.05)
    }

}
