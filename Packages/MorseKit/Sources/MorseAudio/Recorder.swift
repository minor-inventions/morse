import AVFoundation
import MorseCore
import os

public enum RecorderError: LocalizedError {
    case noMicrophone
    case unsupportedFormat

    public var errorDescription: String? {
        switch self {
        case .noMicrophone: "No microphone found."
        case .unsupportedFormat: "The microphone's audio format isn't supported."
        }
    }
}

/// Records from the default microphone, converted to 16 kHz mono as it
/// arrives. The mic is open only between `start()` and `stop()`.
public final class Recorder: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let buffer = OSAllocatedUnfairLock(initialState: [Float]())
    private let lock = NSLock()
    private var running = false
    private let log = Log.make("audio")

    public init() {}

    public func start() throws {
        lock.lock()
        defer { lock.unlock() }
        guard !running else { return }
        buffer.withLock { $0.removeAll(keepingCapacity: true) }

        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        guard inFormat.sampleRate > 0, inFormat.channelCount > 0 else { throw RecorderError.noMicrophone }
        guard
            let outFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: Double(Audio.sampleRate),
                channels: 1, interleaved: false),
            let converter = AVAudioConverter(from: inFormat, to: outFormat)
        else { throw RecorderError.unsupportedFormat }

        let buffer = self.buffer
        let ratio = outFormat.sampleRate / inFormat.sampleRate
        input.installTap(onBus: 0, bufferSize: 1024, format: inFormat) { chunk, _ in
            let capacity = AVAudioFrameCount(Double(chunk.frameLength) * ratio) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
            nonisolated(unsafe) var consumed = false
            var error: NSError?
            converter.convert(to: out, error: &error) { _, status in
                if consumed {
                    status.pointee = .noDataNow
                    return nil
                }
                consumed = true
                status.pointee = .haveData
                return chunk
            }
            guard error == nil, let data = out.floatChannelData else { return }
            let samples = Array(UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
            buffer.withLock { $0.append(contentsOf: samples) }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        running = true
        log.debug("recording at \(inFormat.sampleRate) Hz, \(inFormat.channelCount) ch")
    }

    /// How loud the last `seconds` were. Hands-free listening uses it to stop
    /// on its own after a long silence.
    public func loudness(lastSeconds seconds: Double = 1) -> Float {
        let count = Int(Double(Audio.sampleRate) * seconds)
        return buffer.withLock { Audio.loudness(Array($0.suffix(count))) }
    }

    /// Stops recording and returns everything heard since `start()`.
    public func stop() -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        guard running else { return [] }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
        return buffer.withLock { samples in
            defer { samples.removeAll() }
            return samples
        }
    }
}
