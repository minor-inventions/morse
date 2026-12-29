import Foundation

/// Turns a finished recording into a transcript, one piece at a time so an hour never sits in memory.
struct MeetingWriter: Sendable {
    typealias Transcribe = @Sendable ([Float]) async throws -> String
    let transcribe: Transcribe

    func transcript(of folder: MeetingFolder, who: SpeakerTimeline) async throws -> (said: [Said], asides: [Said]) {
        let call = try await lines(in: folder.call, speaker: MeetingTranscript.them)
        // Talking on through an unmute must not carry what was said before it into the transcript.
        var mic = try await lines(in: folder.mic, speaker: MeetingTranscript.you, cutAt: who.muteChanges)
        // Telling Morse to stop isn't part of the meeting.
        if let last = mic.last, MeetingOrder(last.text, recording: true) == .stop { mic.removeLast() }
        return (
            MeetingTranscript.merge(mic: mic, call: call, who: who),
            MeetingTranscript.asides(mic: mic, call: call, who: who)
        )
    }

    func lines(in file: URL, speaker: String, cutAt cuts: [Double] = []) async throws -> [Said] {
        var lines: [Said] = []
        for range in try Self.pieces(of: file).flatMap({ Self.split($0.range, at: cuts) }) {
            try Task.checkCancellation()
            let text = try await transcribe(try Self.read(range, of: file))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let rate = Double(Utterances.rate)
            lines.append(
                Said(
                    start: Double(range.lowerBound) / rate, end: Double(range.upperBound) / rate,
                    speaker: speaker, text: text))
        }
        return lines
    }

    /// Cut at each of `seconds` inside it, unless that leaves less than a word.
    static func split(_ range: Range<Int>, at seconds: [Double]) -> [Range<Int>] {
        let word = Utterances.rate * 3 / 10
        var parts: [Range<Int>] = []
        var start = range.lowerBound
        for cut in seconds.map({ Int($0 * Double(Utterances.rate)) })
        where cut - start >= word && range.upperBound - cut >= word {
            parts.append(start..<cut)
            start = cut
        }
        return parts + [start..<range.upperBound]
    }

    static func pieces(of file: URL) throws -> [Utterances.Piece] {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var cutter = Utterances()
        var pieces: [Utterances.Piece] = []
        while let data = try handle.read(upToCount: Utterances.frame * 2), data.count == Utterances.frame * 2 {
            let samples = floats(data)
            let level = (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
            if let piece = cutter.add(level) { pieces.append(piece) }
        }
        if let piece = cutter.end() { pieces.append(piece) }
        return pieces
    }

    static func read(_ range: Range<Int>, of file: URL) throws -> [Float] {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(range.lowerBound * 2))
        return floats(try handle.read(upToCount: range.count * 2) ?? Data())
    }

    private static func floats(_ data: Data) -> [Float] {
        data.withUnsafeBytes { bytes in
            (0..<bytes.count / 2).map { Float(bytes.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self)) / 32_768 }
        }
    }
}
