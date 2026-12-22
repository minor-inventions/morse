import Foundation

/// Keep each highlight visible long enough to read its caption.
public struct VisualShot: Sendable, Equatable {
    public let index: Int
    public let duration: Double
    public let start: Date

    public init(index: Int, line: String, start: Date = .now) {
        self.index = index
        self.start = start
        let words = line.split(whereSeparator: \.isWhitespace).count
        duration = min(12, max(3, Double(words) / 2.6 + 0.55, Double(line.count) / 16))
    }
}
