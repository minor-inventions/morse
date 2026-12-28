import MorseCompanion
import SwiftUI

/// Morse noticing you: as the notch or the bottom pill opens under the pointer he ducks, hops with his
/// eyes wide, and settles. Both use this one, so he reacts the same wherever he is.
struct Hello<Face: View>: View {
    /// Plays once each time this turns true, and when the view arrives with it true.
    let greets: Bool
    let reduced: Bool
    @ViewBuilder let face: (HelloBeat) -> Face
    @State private var hellos = 0

    var body: some View {
        let slow = PillPanel.slowdown
        KeyframeAnimator(initialValue: HelloBeat(), trigger: hellos) { beat in
            // Whatever he does next, he doesn't finish the hop first.
            let beat = greets && !reduced ? beat : HelloBeat()
            face(beat)
                .animation(greets || reduced ? nil : .easeOut(duration: 0.1 * slow)) {
                    $0.scaleEffect(x: beat.width, y: beat.height, anchor: .bottom).offset(y: beat.lift)
                }
        } keyframes: { _ in
            KeyframeTrack(\.height) {
                CubicKeyframe(0.84, duration: 0.08 * slow)
                CubicKeyframe(1.1, duration: 0.12 * slow)
                CubicKeyframe(0.95, duration: 0.12 * slow)
                CubicKeyframe(1, duration: 0.14 * slow)
            }
            KeyframeTrack(\.width) {
                CubicKeyframe(1.08, duration: 0.08 * slow)
                CubicKeyframe(0.95, duration: 0.12 * slow)
                CubicKeyframe(1.03, duration: 0.12 * slow)
                CubicKeyframe(1, duration: 0.14 * slow)
            }
            KeyframeTrack(\.lift) {
                CubicKeyframe(0, duration: 0.08 * slow)
                CubicKeyframe(-2.5, duration: 0.12 * slow)
                CubicKeyframe(0, duration: 0.12 * slow)
                CubicKeyframe(0, duration: 0.14 * slow)
            }
            KeyframeTrack(\.eyes) {
                CubicKeyframe(1, duration: 0.08 * slow)
                CubicKeyframe(1.25, duration: 0.12 * slow)
                LinearKeyframe(1.25, duration: 0.12 * slow)
                CubicKeyframe(1, duration: 0.14 * slow)
            }
        }
        .onChange(of: greets, initial: true) { if greets && !reduced { hellos += 1 } }
    }
}

/// One moment of `Hello`. Outside it, so the face's closure can be typed before `Face` is known.
struct HelloBeat {
    /// Shares of his size, and points up (negative).
    var width: CGFloat = 1
    var height: CGFloat = 1
    var lift: CGFloat = 0
    var eyes: CGFloat = 1
}

extension CompanionPose {
    func widened(_ eyes: CGFloat) -> CompanionPose {
        var pose = self
        pose.openness *= eyes
        return pose
    }
}
