import MorseCore
import MorseSpeech

// Only engines known to be on this Mac can hear an unfinished dictation.
// A new SpeechToText implementation gets no recording-time calls by default.
protocol LocalPauseSpeech: SpeechToText, AnyObject {}
extension ParakeetSpeech: LocalPauseSpeech {}
extension CohereSpeech: LocalPauseSpeech {}

/// One active ordinary dictation. The recording task owns its copy and publishes a
/// snapshot after each completed observation. Drop both on cancel, or when the take stops
/// being a dictation (the app's `MorseShell` overloads take care of that by how it started).
public struct PauseDictation: Sendable {
    /// Pass this limit to Recorder.prefix. Longer takes use the ordinary full decode.
    public static let maxSeconds = 90.0
    private static let limit = Int(maxSeconds) * Audio.sampleRate
    private static let frame = Audio.sampleRate / 50
    private static let pause = Audio.sampleRate * 6 / 10
    private static let minimum = 5 * Audio.sampleRate

    private let take: Int
    private let tapped: Bool
    private let longPrompts: Bool
    private var stop: PauseStop?
    private let speech: any LocalPauseSpeech
    private let context: Context
    private let words: WordList
    private var inspected = 0
    private var lastSound = 0
    private var prefix: [Float] = []
    private var text = ""
    private var failed = false

    /// Create after the originating key gesture is known. Only an actual dictation
    /// key tap sets tapped: nothing else that starts or switches a take is a tap.
    /// `package`: the app goes through MorseShell's overloads, which first check the take
    /// started on the dictation key.
    package init?(
        take: Int, tapped: Bool, secret: Bool, pipeline: Pipeline, context: Context,
        longPrompts: Bool = false, stopPhrase: Bool = false
    ) {
        guard longPrompts || (tapped && stopPhrase), !secret,
            let speech = pipeline.speech as? any LocalPauseSpeech
        else { return nil }
        self.take = take
        self.tapped = tapped
        self.longPrompts = longPrompts
        if tapped && stopPhrase { stop = PauseStop() }
        self.speech = speech
        self.context = context
        words = pipeline.words(for: context)
    }

    /// Feed growing Recorder.prefix snapshots from this take in order. No model work
    /// for a short dictation unless the user asked for spoken stopping.
    public mutating func observe(_ samples: [Float]) async {
        guard !Task.isCancelled, samples.count <= Self.limit, samples.count > inspected,
            samples.count >= Audio.shortest + Self.pause,
            stop != nil || (longPrompts && !failed && samples.count >= prefix.count + Self.minimum + Self.pause)
        else { return }
        // Prefixes grow by appending. Revisit a partial frame, never rescan a long quiet room.
        let from = inspected - inspected % Self.frame
        inspected = samples.count
        if let end = Self.speechEnd(in: samples[from...]) { lastSound = end }
        guard lastSound > 0, samples.count - lastSound >= Self.pause else { return }
        await stop?.observe(samples, end: lastSound, speech: speech, words: words)
        let start = prefix.count
        guard longPrompts, !failed, !Task.isCancelled, stop?.checkingCommand != true,
            Self.spans(Self.minimum, in: samples[start...], through: lastSound), samples.starts(with: prefix)
        else { return }
        let section = Array(samples[start...])
        guard Audio.loudness(section) >= Audio.silence,
            let heard = try? await speech.transcribe(section, words: words), !Task.isCancelled,
            let joined = Self.join(text, heard)
        else {
            failed = true
            prefix = []
            text = ""
            return
        }
        prefix = samples
        text = joined
    }

    /// Never guess at punctuation or delete a possible repetition. Ask the engine
    /// about the entire take instead, including the silence between sentences.
    fileprivate static func join(_ left: String, _ right: String) -> String? {
        guard let first = right.first, !right.allSatisfy(\.isWhitespace) else { return nil }
        if left.isEmpty { return right }
        guard left.last == ".", first.isUppercase else { return nil }
        let before = left.split(whereSeparator: \.isWhitespace).map { SpokenEdges.bare(String($0)) }
        let after = right.split(whereSeparator: \.isWhitespace).map { SpokenEdges.bare(String($0)) }
        for length in 1...min(before.count, after.count) {
            if before.suffix(length).elementsEqual(after.prefix(length)) { return nil }
        }
        return left + " " + right
    }

    /// A short word can be inaudible in the average across a long pause. Match
    /// AheadTranscript's 20 ms check, including any partial frame from the flush.
    static func speechEnd(in samples: ArraySlice<Float>) -> Int? {
        guard !samples.isEmpty else { return nil }
        let last = samples.startIndex + (samples.count - 1) / frame * frame
        for start in stride(from: last, through: samples.startIndex, by: -frame) {
            let end = min(start + frame, samples.endIndex)
            if Audio.loudness(Array(samples[start..<end])) >= Audio.silence { return end }
        }
        return nil
    }

    /// A long gap on either side cannot turn a short last word into a standalone clip.
    fileprivate static func spans(_ minimum: Int, in samples: ArraySlice<Float>, through end: Int) -> Bool {
        for start in stride(from: samples.startIndex, through: end - minimum, by: frame) {
            if Audio.loudness(Array(samples[start..<(start + frame)])) >= Audio.silence { return true }
        }
        return false
    }

    /// Recheck against a fresh recorder prefix just before ending a still hands-free tap.
    package func shouldStop(
        _ samples: [Float], take: Int, secret: Bool, pipeline: Pipeline
    ) -> Bool {
        guard !Task.isCancelled, samples.count <= Self.limit, take == self.take, !secret,
            pipeline.speech as AnyObject === speech, stop?.result(in: samples) != nil
        else { return false }
        return pipeline.words(for: context) == words
    }

    /// After Recorder.stop flushes, pass this speech engine and audio to the usual
    /// Pipeline.run. Its silence checks run first, then it supplies the final word list.
    /// Set endedByVoice only if shouldStop actually ended the take, never on a manual stop.
    package func finalAudio(
        _ recorded: [Float], take: Int, secret: Bool,
        speech: any SpeechToText, context: Context, endedByVoice: Bool = false, trace: Trace = Trace()
    ) -> (samples: [Float], speech: any SpeechToText) {
        guard take == self.take else { return (recorded, speech) }
        let samples =
            tapped
            ? trace.measure("trim") {
                Audio.trimmingQuietEnd(recorded, keepingThrough: Self.speechEnd(in: recorded[...]) ?? 0)
            } : recorded
        guard !Task.isCancelled, recorded.count <= Self.limit, !secret, speech as AnyObject === self.speech,
            context == self.context
        else { return (samples, speech) }
        if endedByVoice {
            guard let body = stop?.result(in: recorded) else { return (samples, speech) }
            return (samples, PausedSpeech(engine: speech, words: words, text: body, prefix: samples))
        }
        guard !text.isEmpty else { return (samples, speech) }
        return (samples, PausedSpeech(engine: speech, words: words, text: text, prefix: prefix))
    }
}

private struct PausedSpeech: SpeechToText {
    let engine: any SpeechToText
    let words: WordList
    let text: String
    let prefix: [Float]
    var name: String { engine.name }
    var style: TextRules { engine.style }

    func transcribe(_ samples: [Float]) async throws -> String {
        try await engine.transcribe(samples)
    }

    func transcribe(_ samples: [Float], words: WordList) async throws -> String {
        try Task.checkCancellation()
        if self.words == words, samples.starts(with: prefix) {
            let tail = samples[prefix.count...]
            guard let end = PauseDictation.speechEnd(in: tail) else { return text }
            let section = Array(tail)
            if PauseDictation.spans(Audio.shortest, in: tail, through: end), Audio.loudness(section) >= Audio.silence,
                let last = try? await engine.transcribe(section, words: words),
                let joined = PauseDictation.join(text, last)
            {
                try Task.checkCancellation()
                return joined
            }
        }
        try Task.checkCancellation()
        let full = try await engine.transcribe(samples, words: words)
        try Task.checkCancellation()
        return full
    }
}
