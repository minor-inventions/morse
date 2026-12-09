import AVFoundation
import Foundation

/// The shapes audio comes back from voices in.
public enum AudioFormat: Sendable, Equatable, Codable {
    /// Raw 16-bit little-endian mono PCM at this rate.
    case pcm16(rate: Int)
    /// A WAV file (any PCM rate; the header says).
    case wav
    /// A compressed file (`mp3`, `ogg`, …), decoded through AVFoundation.
    case compressed(ext: String)

    /// The extension a saved copy gets.
    public var fileExtension: String {
        switch self {
        case .pcm16, .wav: "wav"
        case .compressed(let ext): ext
        }
    }
}

public enum PCM {
    /// 16-bit little-endian PCM, what `linear16` / `pcm_s16le` mean.
    public static func int16(_ samples: ArraySlice<Float>) -> Data {
        var data = Data(capacity: samples.count * 2)
        for sample in samples {
            let value = Int16(max(-1, min(1, sample)) * Float(Int16.max))
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    public static func floats(_ data: Data) -> [Float] {
        let bytes = [UInt8](data)
        return (0..<bytes.count / 2).map { index in
            Float(Int16(bitPattern: UInt16(bytes[2 * index]) | UInt16(bytes[2 * index + 1]) << 8)) / 32768
        }
    }
}

public enum WAV {
    /// A 16-bit mono WAV of `samples` at `rate`.
    public static func encode(_ samples: [Float], rate: Int) -> Data {
        encode(pcm: PCM.int16(samples[...]), rate: rate)
    }

    /// A 16-bit mono WAV around raw PCM bytes.
    public static func encode(pcm: Data, rate: Int) -> Data {
        var data = Data()
        func u32(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8))
        u32(UInt32(36 + pcm.count))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16)
        u16(1)
        u16(1)
        u32(UInt32(rate))
        u32(UInt32(rate * 2))
        u16(2)
        u16(16)
        data.append(contentsOf: Array("data".utf8))
        u32(UInt32(pcm.count))
        data.append(pcm)
        return data
    }

    /// Mono samples and rate from a 16-bit or 32-bit-float PCM WAV (the first channel if
    /// there are more). `nil` if it isn't one. A data chunk whose size is unknown
    /// (streamed WAVs say 0 or 0xFFFFFFFF) runs to the end.
    public static func decode(_ data: Data) -> (samples: [Float], rate: Int)? {
        let bytes = [UInt8](data)
        guard bytes.count >= 12, bytes[0..<4] == [0x52, 0x49, 0x46, 0x46], bytes[8..<12] == [0x57, 0x41, 0x56, 0x45]
        else { return nil }
        func u32(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16 | Int(bytes[at + 3]) << 24 }
        func u16(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 }
        var at = 12
        var rate = 0
        var channels = 1
        var bits = 16
        var float = false
        while at + 8 <= bytes.count {
            let id = String(decoding: bytes[at..<at + 4], as: UTF8.self)
            var size = u32(at + 4)
            let body = at + 8
            if id == "fmt ", body + 16 <= bytes.count {
                float = u16(body) == 3
                channels = max(1, u16(body + 2))
                rate = u32(body + 4)
                bits = u16(body + 14)
            } else if id == "data" {
                if size == 0 || size == 0xFFFF_FFFF || body + size > bytes.count { size = bytes.count - body }
                let width = bits / 8 * channels
                guard rate > 0, width > 0 else { return nil }
                var samples: [Float] = []
                samples.reserveCapacity(size / width)
                var frame = body
                while frame + width <= body + size {
                    if float && bits == 32 {
                        samples.append(Float(bitPattern: UInt32(u32(frame))))
                    } else if bits == 16 {
                        samples.append(Float(Int16(bitPattern: UInt16(u16(frame)))) / 32768)
                    } else {
                        return nil
                    }
                    frame += width
                }
                return (samples, rate)
            }
            at = body + size + (size % 2)
        }
        return nil
    }
}

public enum Decode {
    /// Mono samples at 16 kHz, what Parakeet listens to, from audio in `format`.
    public static func samples16k(_ data: Data, format: AudioFormat) throws -> [Float] {
        let (samples, rate) = try samples(data, format: format)
        return resample(samples, from: rate, to: 16_000)
    }

    public static func samples(_ data: Data, format: AudioFormat) throws -> (samples: [Float], rate: Int) {
        switch format {
        case .pcm16(let rate):
            return (PCM.floats(data), rate)
        case .wav:
            guard let decoded = WAV.decode(data) else { throw CloudFailure("not a PCM WAV") }
            return decoded
        case .compressed(let ext):
            if let decoded = WAV.decode(data) { return decoded }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("cloud-bench-\(UUID()).\(ext)")
            try data.write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            let audio = try AVAudioFile(forReading: file)
            let format = audio.processingFormat
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(audio.length)) else {
                throw CloudFailure("couldn't decode the \(ext) audio")
            }
            try audio.read(into: buffer)
            guard let channel = buffer.floatChannelData?[0] else { throw CloudFailure("couldn't decode the \(ext) audio") }
            return (Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))), Int(format.sampleRate))
        }
    }

    /// Through AVAudioConverter, so going down from 24 or 44.1 kHz filters what 16 kHz can't hold.
    public static func resample(_ samples: [Float], from rate: Int, to target: Int) -> [Float] {
        guard rate != target, !samples.isEmpty,
            let source = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1),
            let destination = AVAudioFormat(standardFormatWithSampleRate: Double(target), channels: 1),
            let converter = AVAudioConverter(from: source, to: destination),
            let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(samples.count))
        else { return samples }
        input.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { input.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        let capacity = AVAudioFrameCount(Double(samples.count) * Double(target) / Double(rate)) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: destination, frameCapacity: capacity) else { return samples }
        nonisolated(unsafe) var fed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if fed {
                status.pointee = .endOfStream
                return nil
            }
            fed = true
            status.pointee = .haveData
            return input
        }
        guard error == nil, let channel = output.floatChannelData?[0] else { return samples }
        return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
    }
}
