import AVFoundation
import MorseCore
import os

/// When the user was talking to Morse rather than to the room, so a meeting being recorded can leave it out.
/// Every `Recorder` marks its takes. Times are host times, the clock audio is stamped with.
public final class OwnSpeech: Sendable {
    public static let shared = OwnSpeech()

    private struct Take {
        let start: UInt64
        var end: UInt64?
    }

    private let takes = OSAllocatedUnfairLock(initialState: [Int: Take]())
    /// The converter hands a sample over a moment off its true time.
    private static let margin = AVAudioTime.hostTime(forSeconds: 0.05)
    /// Audio is handed over well within this of being heard.
    private static let kept = AVAudioTime.hostTime(forSeconds: 60)

    public init() {}

    func begin(at start: UInt64) -> Int {
        takes.withLock { takes in
            takes = takes.filter { $0.value.end.map { $0 + Self.kept > start } ?? true }
            let id = (takes.keys.max() ?? 0) + 1
            takes[id] = Take(start: start)
            return id
        }
    }

    func end(_ id: Int, at end: UInt64) {
        takes.withLock { $0[id]?.end = end }
    }

    /// Blanks what was said to Morse in 16 kHz `samples`, the last of which was heard at `end`.
    public func silence(_ samples: inout [Float], endingAt end: UInt64) {
        let takes = takes.withLock { Array($0.values) }
        guard !takes.isEmpty else { return }
        /// The sample heard at `time`. It can be before the first or after the last.
        func index(_ time: UInt64) -> Int {
            let away =
                time > end
                ? AVAudioTime.seconds(forHostTime: time - end) : -AVAudioTime.seconds(forHostTime: end - time)
            return samples.count + Int((away * Double(Audio.sampleRate)).rounded())
        }
        for take in takes {
            let from = max(0, index(take.start - min(take.start, Self.margin)))
            let to = min(samples.count, take.end.map { index($0 + Self.margin) } ?? samples.count)
            if from < to { for i in from..<to { samples[i] = 0 } }
        }
    }
}
