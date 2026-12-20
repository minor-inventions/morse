/// Three recent peaks on a 0...10 scale, oldest first. No samples or transcript.
public struct VoiceLevels: Codable, Hashable, Sendable {
    public let first: UInt8
    public let middle: UInt8
    public let last: UInt8
    public init(first: UInt8 = 0, middle: UInt8 = 0, last: UInt8 = 0) {
        self.first = first
        self.middle = middle
        self.last = last
    }
}
