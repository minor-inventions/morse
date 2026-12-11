import MorseCore

/// The transcript made from a recording's prefix while Smart Turn judges that same audio.
public struct AheadTranscript: Sendable {
    private let take: Int
    private let pause: Int
    private let sampleEnd: Int
    public let text: Task<String?, Never>

    public init(take: Int, pause: Int, sampleEnd: Int, text: Task<String?, Never>) {
        self.take = take
        self.pause = pause
        self.sampleEnd = sampleEnd
        self.text = text
    }

    public func matches(take: Int, pause: Int?) -> Bool {
        self.take == take && self.pause == pause
    }

    /// After the recorder waits for its tail and flushes, choose the transcript and
    /// samples together so any new speech that invalidates reuse survives trimming.
    public static func finalAudio(
        _ samples: [Float], ahead: Self?, take: Int, pause: Int?, trimQuiet: Bool, trace: Trace
    ) -> (samples: [Float], transcript: Task<String?, Never>?) {
        let captured = ahead.flatMap { prefix -> Self? in
            guard prefix.take == take, prefix.sampleEnd > 0, prefix.sampleEnd <= samples.count else { return nil }
            return prefix
        }
        let speechEnd = captured?.lastSpeechEnd(in: samples)
        let transcript = captured.flatMap { $0.pause == pause && speechEnd == nil ? $0.text : nil }
        guard trimQuiet else { return (samples, transcript) }
        let trimmed = trace.measure("trim") { Audio.trimmingQuietEnd(samples, keepingThrough: speechEnd ?? 0) }
        return (trimmed, transcript)
    }

    private func lastSpeechEnd(in samples: [Float]) -> Int? {
        // A short word can be lost in the average over a long quiet suffix.
        let frame = Audio.sampleRate / 50  // 20 ms
        var speechEnd: Int?
        for start in stride(from: sampleEnd, to: samples.count, by: frame) {
            let end = min(start + frame, samples.count)
            if Audio.loudness(Array(samples[start..<end])) >= Audio.silence { speechEnd = end }
        }
        return speechEnd
    }
}
