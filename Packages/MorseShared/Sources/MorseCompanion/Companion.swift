import MorseDesign
import SwiftUI

public enum CompanionExpression: Sendable {
    case rest, listening, processing, thinking, working, calculating, speaking, landed

    /// All positions are in the sidebar's 25 × 18.5 point coordinate system.
    public var gaze: CGSize {
        switch self {
        case .rest, .listening, .speaking, .landed: CGSize(width: -0.5, height: 0.5)
        case .processing: CGSize(width: -2, height: 0)
        case .thinking: CGSize(width: -1.25, height: -2.5)
        case .calculating: CGSize(width: -2, height: 2)
        case .working: CGSize(width: 3, height: 0)
        }
    }
}

/// The host can direct his attention without changing the drawing.
public struct CompanionPose: Sendable {
    public var gaze: CGSize?
    public var openness: CGFloat = 1
    public var eyeWidth: CGFloat = 1
    /// How much of each open eye a flat upper lid covers, 0...1: sleepy at 0.4.
    public var lid: CGFloat = 0
    public var closed = false
    public var smiling = false
    public var mirrored = false

    public init() {}
}

struct CompanionGeometry {
    let size: CGSize
    let scale: CGFloat

    init(height: CGFloat, vertical: Bool) {
        let head = MorseBrand.head
        size = vertical ? CGSize(width: head.height, height: head.width) : head
        scale = height / size.height
    }
}

/// Each surface sets its own sampling rate and number of bars.
public struct MeterBar: View {
    let width: CGFloat
    let height: CGFloat

    public init(width: CGFloat, resting: CGFloat, range: CGFloat, level: CGFloat) {
        self.width = width
        self.height = resting + range * min(1, max(0, level))
    }

    public var body: some View {
        Capsule().frame(width: width, height: height)
    }
}
