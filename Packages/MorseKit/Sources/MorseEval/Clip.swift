import AVFoundation
import Foundation
import MorseCore

/// Reads, writes and synthesizes 16 kHz mono WAV clips.
public enum Clip {
    public struct Unreadable: Error, CustomStringConvertible {
        public let description: String
    }

    /// Has macOS `say` speak the prompt into a 16 kHz mono WAV, at `rate` words a minute if set.
    public static func synthesize(_ text: String, voice: String? = nil, rate: Int? = nil, to url: URL) throws {
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        let speaker = voice.map { ["-v", $0] } ?? []
        let speed = rate.map { ["-r", String($0)] } ?? []
        say.arguments = speaker + speed + ["--data-format=LEF32@16000", "-o", url.path, text]
        try say.run()
        say.waitUntilExit()
        guard say.terminationStatus == 0 else {
            throw Unreadable(description: "say failed for voice \(voice ?? "system default")")
        }
    }

    public static func read(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard format.sampleRate == Double(Audio.sampleRate), format.channelCount == 1 else {
            throw Unreadable(description: "\(url.lastPathComponent) must be 16 kHz mono, got \(format)")
        }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_384),
            let data = buffer.floatChannelData
        else { throw Unreadable(description: "Couldn't read \(url.lastPathComponent)") }
        // One read can return fewer frames than asked for, so keep going to the end.
        var samples: [Float] = []
        samples.reserveCapacity(Int(file.length))
        while file.framePosition < file.length {
            try file.read(into: buffer)
            if buffer.frameLength == 0 { break }
            samples.append(contentsOf: UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
        }
        return samples
    }

    public static func write(_ samples: [Float], to url: URL) throws {
        guard
            let format = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: Double(Audio.sampleRate), channels: 1,
                interleaved: false),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))
        else { throw Unreadable(description: "Couldn't make a buffer for \(url.lastPathComponent)") }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        if let channel = buffer.floatChannelData?[0] {
            for (index, sample) in samples.enumerated() { channel[index] = sample }
        }
        try? FileManager.default.removeItem(at: url)
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        file.close()
    }
}
