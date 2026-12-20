import SwiftUI

public struct CompanionBeat: Sendable {
    public var dot: CGFloat
    public var lift: CGFloat = 0
    public var tilt: Double
    public var wink: CGFloat
    public var spin: Double?

    public init(dot: CGFloat = 0, tilt: Double = 0, wink: CGFloat = 1, spin: Double? = nil) {
        self.dot = dot
        self.tilt = tilt
        self.wink = wink
        self.spin = spin
    }

    /// The dot leads the tilt. The face rises and holds the wink through landing.
    @KeyframesBuilder<CompanionBeat>
    public static func greeting() -> some Keyframes<CompanionBeat> {
        KeyframeTrack(\.dot) {
            CubicKeyframe(1.5, duration: 0.07)
            CubicKeyframe(-7, duration: 0.15)
            CubicKeyframe(0.6, duration: 0.15)
            CubicKeyframe(-1.5, duration: 0.08)
            CubicKeyframe(0, duration: 0.11)
        }
        KeyframeTrack(\.lift) {
            CubicKeyframe(1.5, duration: 0.13)
            CubicKeyframe(-3, duration: 0.17)
            CubicKeyframe(0.5, duration: 0.16)
            CubicKeyframe(0, duration: 0.13)
        }
        KeyframeTrack(\.tilt) {
            CubicKeyframe(3, duration: 0.13)
            CubicKeyframe(-11, duration: 0.19)
            CubicKeyframe(-8, duration: 0.21)
            CubicKeyframe(0, duration: 0.21)
        }
        KeyframeTrack(\.wink) {
            LinearKeyframe(1, duration: 0.18)
            LinearKeyframe(0, duration: 0.07)
            LinearKeyframe(0, duration: 0.26)
            CubicKeyframe(1, duration: 0.13)
        }
    }
}
