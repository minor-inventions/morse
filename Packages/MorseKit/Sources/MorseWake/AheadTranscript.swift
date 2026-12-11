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

    /// Check the full recording after the recorder has waited for the tail and flushed.
    public func reusableText(take: Int, pause: Int?, samples: [Float]) -> Task<String?, Never>? {
        guard matches(take: take, pause: pause), sampleEnd > 0, sampleEnd <= samples.count else { return nil }
        // A short word can be lost in the average over a long quiet suffix.
        let frame = Audio.sampleRate / 50  // 20 ms
        for start in stride(from: sampleEnd, to: samples.count, by: frame) {
            let slice = Array(samples[start..<min(start + frame, samples.count)])
            guard Audio.loudness(slice) < Audio.silence else { return nil }
        }
        return text
    }
}
