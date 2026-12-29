import Foundation
import MorseText
import NaturalLanguage

/// Turns a finished recording into a transcript, one piece at a time so an hour never sits in memory.
struct MeetingWriter: Sendable {
    let transcribe: Meetings.Transcribe

    func transcript(of folder: MeetingFolder, who: SpeakerTimeline) async throws -> (said: [Said], asides: [Said]) {
        let call = try await lines(in: folder.call, speaker: MeetingTranscript.them)
        // Talking on through an unmute must not carry what was said before it into the transcript. What was
        // said while muted, outside a note, is never even transcribed.
        var mic = try await lines(in: folder.mic, speaker: MeetingTranscript.you, cutAt: who.micCuts) {
            who.place(from: $0, to: $1) != .nowhere
        }
        // Telling Morse to stop isn't part of the meeting.
        if let last = mic.last, MeetingOrder(last.text, recording: true) == .stop { mic.removeLast() }
        return (
            Self.tidied(MeetingTranscript.merge(mic: mic, call: call, who: who)),
            Self.tidied(MeetingTranscript.asides(mic: mic, call: call, who: who))
        )
    }

    /// Without "um"s, where people speak English.
    static func tidied(_ said: [Said]) -> [Said] {
        let overall = language(of: said.map(\.text).joined(separator: " "))
        return said.compactMap { line in
            let text = Hesitations.removed(from: line.text)
            guard text != line.text else { return line }
            // A few words are little to tell a language by, so they go with the rest, unless they're clearly
            // another: "Treffen wir uns um acht?" in an English meeting. Judged without the "um", which
            // is itself a word elsewhere.
            let long = line.text.split(separator: " ").count >= 8
            let english =
                long
                ? (language(of: line.text) ?? overall) == .english
                : overall == .english && !isClearlyForeign(text)
            guard english else { return line }
            var line = line
            line.text = text
            return text.isEmpty ? nil : line
        }
    }

    private static func isClearlyForeign(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first else { return false }
        return best.key != .english && best.value >= 0.8
    }

    private static func language(of text: String) -> NLLanguage? {
        NLLanguageRecognizer.dominantLanguage(for: String(text.prefix(5_000)))
    }

    func lines(
        in file: URL, speaker: String, cutAt cuts: [Double] = [],
        keeps: (Double, Double) -> Bool = { _, _ in true }
    ) async throws -> [Said] {
        var lines: [Said] = []
        let rate = Double(Utterances.rate)
        for range in try Self.pieces(of: file).flatMap({ Self.split($0.range, at: cuts) }) {
            try Task.checkCancellation()
            let (start, end) = (Double(range.lowerBound) / rate, Double(range.upperBound) / rate)
            guard keeps(start, end) else { continue }
            let text = try await transcribe(try Self.read(range, of: file))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            lines.append(Said(start: start, end: end, speaker: speaker, text: text))
        }
        return lines
    }

    /// Cut at each of `seconds` inside it, unless that leaves less than a word.
    static func split(_ range: Range<Int>, at seconds: [Double]) -> [Range<Int>] {
        let word = Utterances.rate * 3 / 10
        var parts: [Range<Int>] = []
        var start = range.lowerBound
        for cut in seconds.filter(\.isFinite).map({ Int($0 * Double(Utterances.rate)) })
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
