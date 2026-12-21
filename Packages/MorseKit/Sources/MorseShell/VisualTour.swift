import Foundation

/// A shot lasts exactly as long as the local voice's PCM buffer. Silent tours
/// use a bounded reading time and never need to synthesize speech.
public struct VisualShot: Sendable, Equatable {
    public let index: Int
    public let duration: Double
    public let start: Date

    public init(index: Int, line: String, audioSeconds: Double?, start: Date = .now) {
        self.index = index
        self.start = start
        if let seconds = audioSeconds, seconds.isFinite, seconds > 0 {
            duration = seconds
        } else {
            let words = line.split(whereSeparator: \.isWhitespace).count
            duration = min(12, max(3, Double(words) / 2.6 + 0.55, Double(line.count) / 16))
        }
    }
}
