import AVFoundation
import Foundation
import MorseCore

/// Reads and writes 16 kHz mono WAV clips.
public enum Clip {
    public struct Unreadable: Error, CustomStringConvertible {
        public let description: String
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
        samples.withUnsafeBufferPointer { source in
            buffer.floatChannelData![0].update(from: source.baseAddress!, count: samples.count)
        }
        try? FileManager.default.removeItem(at: url)
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        file.close()
    }
}

/// Your own recorded test prompts (`just record-evals`). Clips and their list live in
/// Morse's Application Support folder, never in the repo. The list is a `TestSet`, so
/// `just eval --mine` scores it exactly like the synthetic set.
public struct Recordings: Sendable {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// ~/Library/Application Support/Morse/Recordings
    public static var standard: Recordings {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Recordings(folder: support.appendingPathComponent("Morse/Recordings", isDirectory: true))
    }

    public var listURL: URL { folder.appendingPathComponent("recordings.json") }

    public var exists: Bool { FileManager.default.fileExists(atPath: listURL.path) }

    public func clipURL(for id: String) -> URL { folder.appendingPathComponent("\(id).wav") }

    /// The recorded set, or an empty one if nothing has been recorded yet.
    public func load() throws -> TestSet {
        exists ? try TestSet.load(listURL) : TestSet(name: "mine", voices: [], prompts: [])
    }

    /// Prompts from `script` that don't have a clip yet, in script order.
    public func toRecord(from script: [Prompt]) throws -> [Prompt] {
        let done = Set(try load().prompts.map(\.id))
        return script.filter { !done.contains($0.id) }
    }

    /// Saves the clip for `prompt` and adds it to the list, replacing any earlier take.
    public func save(_ samples: [Float], for prompt: Prompt) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Clip.write(samples, to: clipURL(for: prompt.id))

        var set = try load()
        let recorded = Prompt(
            id: prompt.id, say: nil, audio: clipURL(for: prompt.id).lastPathComponent,
            expected: prompt.expected, codeWords: prompt.codeWords)
        if let index = set.prompts.firstIndex(where: { $0.id == prompt.id }) {
            set.prompts[index] = recorded
        } else {
            set.prompts.append(recorded)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(set).write(to: listURL, options: .atomic)
    }
}
