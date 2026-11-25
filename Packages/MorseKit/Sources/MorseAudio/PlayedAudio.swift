import AVFoundation
import MorseCore

/// Recorded audio fed to `Recorder` in place of the mic, in real time and the
/// way the mic hands it over: in chunks, each one only once it has been "heard"
/// in full. After the audio ends it carries on with silence, like a quiet room.
/// For tests and the live test (`just live-test`): the same code runs from
/// `Recorder.stop()` on, without anyone talking.
public final class PlayedAudio: AudioSource, @unchecked Sendable {
    // @unchecked: `timer` is touched only by start and stop, which Recorder
    // calls one at a time; the timer's handler reads only immutable state and `next`,
    // which only it touches.
    private let samples: [Float]
    private let format: AVAudioFormat
    private let chunk: Int
    private let queue = DispatchQueue(label: "fyi.savi.morse.played-audio", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var next = 0

    /// `samples` at `sampleRate` (mono), handed over `chunkSeconds` at a time,
    /// scaled by `gain` (below 1 for a quiet mic).
    public init(_ samples: [Float], sampleRate: Double = 48_000, chunkSeconds: Double = 0.1, gain: Float = 1) {
        self.samples = gain == 1 ? samples : samples.map { $0 * gain }
        self.format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        self.chunk = Int(sampleRate * chunkSeconds)
    }

    /// A file in any format AVFoundation reads, as mono at its own rate.
    public convenience init(contentsOf url: URL, gain: Float = 1) throws {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)),
            (try? file.read(into: buffer)) != nil, let data = buffer.floatChannelData
        else { throw RecorderError.unsupportedFormat }
        let samples = Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
        self.init(samples, sampleRate: format.sampleRate, gain: gain)
    }

    public func start(_ deliver: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws -> AVAudioFormat {
        let began = mach_absolute_time()
        let rate = format.sampleRate
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        let length = Double(chunk) / rate
        timer.schedule(deadline: .now() + length, repeating: length, leeway: .milliseconds(1))
        timer.setEventHandler { [self] in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(chunk)),
                let data = buffer.floatChannelData
            else { return }
            buffer.frameLength = AVAudioFrameCount(chunk)
            for index in 0..<chunk {
                let at = next + index
                data[0][index] = at < samples.count ? samples[at] : 0
            }
            next += chunk
            deliver(buffer, began + AVAudioTime.hostTime(forSeconds: Double(next) / rate))
        }
        self.timer = timer
        timer.resume()
        return format
    }

    public func stop() {
        guard let timer else { return }
        timer.cancel()
        // Wait out a handler already running, so nothing is delivered after this.
        queue.sync {}
        self.timer = nil
    }
}
