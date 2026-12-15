import AVFoundation
import MorseAudio
import MorseCore
import Synchronization
import Testing

/// Replays buffered chunks inside start, then accepts live batches through send.
private final class SyntheticMic: AudioSource {
    let chunks: [(end: Double, level: Float)]
    private let callback = Mutex<(@Sendable (AVAudioPCMBuffer, UInt64) -> Void)?>(nil)

    init(_ chunks: [(Double, Float)]) { self.chunks = chunks }

    func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        callback.withLock { $0 = deliver }
        return try send(chunks)
    }

    @discardableResult
    func send(_ chunks: [(Double, Float)], endingAt now: UInt64 = mach_absolute_time()) throws -> AVAudioFormat {
        let deliver = try #require(callback.withLock { $0 })
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: Double(Audio.sampleRate), channels: 1))
        for (end, level) in chunks {
            let chunk = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_600))
            chunk.frameLength = 1_600
            let channel = try #require(chunk.floatChannelData?[0])
            channel.update(repeating: level, count: 1_600)
            deliver(chunk, now - AVAudioTime.hostTime(forSeconds: -end))
        }
        return format
    }

    func stop() { callback.withLock { $0 = nil } }
}

@Suite struct RecorderInterruptionTests {
    @Test("A late first delivery is incomplete only if the opening frames are missing", arguments: [true, false])
    func firstDelivery(missingStart: Bool) async throws {
        let recorder = Recorder()
        let mic = SyntheticMic([])
        try recorder.start(from: mic)
        let opened = mach_absolute_time()
        // timing-ok: counts come from the real time elapsed, so a late wake can't fail it
        try await Task.sleep(for: .milliseconds(1300))
        let now = mach_absolute_time()
        // Both batches end now. One covers only the final 300 ms, the other
        // includes every 100 ms chunk since the source opened.
        let count = missingStart ? 3 : Int(AVAudioTime.seconds(forHostTime: now - opened) * 10)
        try mic.send((0..<count).reversed().map { (-Double($0) / 10, 0.1) }, endingAt: now)
        #expect(!recorder.isStalled)
        let take = recorder.stopRecording()
        #expect(take.interrupted == missingStart)
        #expect(take.samples.count == count * 1_600)
    }

    @Test("A dead source still yields the spoken prefix, marked incomplete")
    func stalled() throws {
        let recorder = Recorder()
        try recorder.start(from: SyntheticMic([(-4.2, 0.1), (-4.1, 0.1), (-4, 0.1)]))
        #expect(recorder.isStalled)
        let take = recorder.stopRecording()
        #expect(take.interrupted)
        #expect(take.samples.count == 4_800)
        #expect(Audio.loudness(take.samples) > 0.05)
        #expect(!recorder.isStalled)
        #expect(recorder.recent(seconds: 5).isEmpty)
    }

    @Test("Release before the stall timer fires still catches missing audio")
    func release() throws {
        let recorder = Recorder()
        try recorder.start(from: SyntheticMic([(-1, 0.1)]))
        #expect(!recorder.isStalled)
        #expect(recorder.stopRecording().interrupted)
    }

    @Test("A resumed source with a hole stays incomplete, and the next take starts clean")
    func resumed() throws {
        let recorder = Recorder()
        try recorder.start(from: SyntheticMic([(-2, 0.1), (-0.1, 0.1), (0, 0.1)]))
        #expect(!recorder.isStalled)
        let take = recorder.stopRecording()
        #expect(take.interrupted)
        #expect(take.samples.count == 4_800)
        try recorder.start(from: SyntheticMic([(-0.3, 0.1), (-0.1, 0.1), (0, 0.1)]))
        #expect(!recorder.stopRecording().interrupted)
    }

    @Test("Regular quiet frames, even digital silence, are not a disconnected mic", arguments: [Float(0), 0.0001])
    func quiet(level: Float) throws {
        let recorder = Recorder()
        let chunks = (0...40).reversed().map { (-Double($0) / 10, level) }
        try recorder.start(from: SyntheticMic(chunks))
        #expect(!recorder.isStalled)
        let take = recorder.stopRecording()
        #expect(!take.interrupted)
        #expect(Audio.loudness(take.samples) < Audio.silence)
    }
}
