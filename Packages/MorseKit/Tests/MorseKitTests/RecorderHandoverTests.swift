import AVFoundation
import Foundation
import MorseCore
import Testing
import os

@testable import MorseAudio

/// The assistant opens a new mic for every take and frees it when the take ends. Freeing an
/// audio engine is slow, so the recording is handed over first. The mic itself must already be
/// closed by then.
@Suite struct RecorderHandoverTests {
    private let queue = DispatchQueue(label: "handover-tests")

    /// One take the way the assistant runs it: only the recorder keeps the source.
    private func take(_ events: MicLog, _ name: String, rate: Double = 48_000, channels: AVAudioChannelCount = 1)
        -> Recorder
    {
        let recorder = Recorder(mic: { Microphone() }, hostTime: { OneTakeMic.clock })
        let source = OneTakeMic(events, name, rate: rate, channels: channels)
        queue.async { try? recorder.start(from: source) }
        return recorder
    }

    @Test("The mic is closed, then the recording is handed over, then the mic is freed")
    func order() {
        let events = MicLog()
        let recorder = take(events, "a")
        queue.sync {
            recorder.stopRecording { heard in
                events.add("handed over")
                #expect(heard.samples.count == 1_600)
                #expect(!heard.interrupted)
            }
            // Freed here on the audio queue, not whenever the recorder goes away.
            events.add("returned")
        }
        #expect(events.all == ["a started", "a stopped", "handed over", "a freed", "returned"])
        withExtendedLifetime(recorder) {}
    }

    @Test("Both ways of stopping return the same recording")
    func sameRecording() {
        let events = MicLog()
        let old = take(events, "a"), new = take(events, "b")
        queue.sync {
            let expected = old.stopRecording()
            new.stopRecording { heard in
                #expect(heard.samples == expected.samples)
                #expect(heard.interrupted == expected.interrupted)
            }
        }
    }

    @Test("A take started while the last mic is being freed waits for it, and hears its own device")
    func backToBack() {
        let events = MicLog()
        let first = take(events, "a")
        let next = OSAllocatedUnfairLock<Recorder?>(initialState: nil)
        queue.sync {
            first.stopRecording { _ in
                // Another device this time: a different rate and channel count.
                let second = take(events, "b", rate: 24_000, channels: 2)
                next.withLock { $0 = second }
                events.add("next asked for")
            }
        }
        queue.sync {
            next.withLock { $0 }?.stopRecording { heard in #expect(heard.samples.count == 1_600) }
        }
        #expect(
            events.all == [
                "a started", "a stopped", "next asked for", "a freed", "b started", "b stopped", "b freed",
            ])
    }

    @Test("A cancelled take closes and frees its mic, and a late release hands over nothing")
    func cancelled() {
        let events = MicLog()
        let recorder = take(events, "a")
        queue.sync {
            _ = recorder.stop()
            events.add("cancelled")
            recorder.stopRecording { heard in #expect(heard.samples.isEmpty && !heard.interrupted) }
        }
        #expect(events.all == ["a started", "a stopped", "a freed", "cancelled"])
    }

    @Test("A mic that fails to start is freed at once, and the release still hands over an empty take")
    func failedStart() {
        let events = MicLog()
        let recorder = Recorder(mic: { Microphone() }, hostTime: { OneTakeMic.clock })
        queue.sync {
            #expect(throws: RecorderError.self) { try recorder.start(from: OneTakeMic(events, "a", rate: nil)) }
            var handedOver = 0
            recorder.stopRecording { heard in
                handedOver += 1
                #expect(heard.samples.isEmpty)
            }
            #expect(handedOver == 1)
        }
        #expect(events.all == ["a freed"])
    }

    @Test("Over 100 takes, every mic is freed before the next one opens")
    func nothingPilesUp() {
        let events = MicLog()
        for _ in 0..<100 {
            let recorder = take(events, "a")
            queue.async { recorder.stopRecording { _ in events.add("handed over") } }
        }
        queue.sync {}
        let one = ["a started", "a stopped", "handed over", "a freed"]
        #expect(events.all == Array(repeating: one, count: 100).flatMap { $0 })
    }

    @Test("Dictation keeps its one mic from take to take")
    func dictationKeepsItsMic() throws {
        let events = MicLog()
        let recorder = Recorder(mic: { OneTakeMic(events, "kept") }, hostTime: { OneTakeMic.clock })
        for _ in 0..<3 {
            try recorder.start()
            #expect(recorder.stopRecording().samples.count == 1_600)
        }
        #expect(events.all == Array(repeating: ["kept started", "kept stopped"], count: 3).flatMap { $0 })
        withExtendedLifetime(recorder) {}
    }
}

private final class MicLog: Sendable {
    private let log = OSAllocatedUnfairLock(initialState: [String]())
    var all: [String] { log.withLock { $0 } }
    func add(_ event: String) { log.withLock { $0.append(event) } }
}

/// 100 ms of sound, delivered as the take starts, on a clock that stands still: stopping never
/// waits for more. It logs when it's started, stopped and freed. A nil `rate` fails to start.
private final class OneTakeMic: AudioSource {
    static let clock: UInt64 = 1_000_000_000
    private let events: MicLog
    private let name: String
    private let rate: Double?
    private let channels: AVAudioChannelCount

    init(_ events: MicLog, _ name: String, rate: Double? = 48_000, channels: AVAudioChannelCount = 1) {
        self.events = events
        self.name = name
        self.rate = rate
        self.channels = channels
    }

    deinit { events.add("\(name) freed") }

    func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        guard let rate, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels),
            let chunk = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate / 10))
        else { throw RecorderError.noMicrophone }
        chunk.frameLength = chunk.frameCapacity
        for channel in 0..<Int(channels) {
            for frame in 0..<Int(chunk.frameLength) { chunk.floatChannelData![channel][frame] = 0.1 }
        }
        events.add("\(name) started")
        deliver(chunk, Self.clock + AVAudioTime.hostTime(forSeconds: 0.1))
        return format
    }

    func stop() { events.add("\(name) stopped") }
}
