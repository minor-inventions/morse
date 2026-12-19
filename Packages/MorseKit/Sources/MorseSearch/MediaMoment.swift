import Foundation

public struct MediaMoment: Sendable, Equatable {
    public enum Track: String, Sendable { case frame, sound }
    public let track: Track
    public let seconds: Int

    public var time: String {
        let minutes = seconds / 60
        if minutes >= 60 { return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, seconds % 60) }
        return String(format: "%d:%02d", minutes, seconds % 60)
    }

    static let frameInterval = 3
    static let audioWindow = 30
    static let audioHop = 25
    static let sampleRate = 16_000
}
