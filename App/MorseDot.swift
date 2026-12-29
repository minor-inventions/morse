import MorseShell
import SwiftUI

/// Morse's companion: the one dot on his left. It's part of him, so wherever he's at rest or ready, it's
/// there; while he works it's `WorkingDots`, and a voice, a check or a badge takes its place
/// (docs/design/system.md, "Morse's dot").
struct MorseDot: View {
    /// Orange: a coding agent waits.
    var waiting = false
    var size = Look.dotSize
    @Environment(\.lit) private var lit

    /// He turns green or amber with the light, and his dot with him.
    private var tone: Color? {
        guard let mood = lit?.mood else { return nil }
        return mood.trouble > 0 ? Lit.Tone.trouble.ink : mood.finished > 0 ? Lit.Tone.done.ink : nil
    }

    var body: some View {
        ZStack {
            Circle().fill(tone ?? (lit == nil ? Look.capsuleInk : .white)).opacity(waiting ? 0 : 1)
            Circle().fill(Look.waitingDot).opacity(waiting ? 1 : 0)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Dot, dash, dot: he's working. The same three beside the camera and in the pill.
struct WorkingDots: View {
    nonisolated static let width: CGFloat = 28
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lit) private var lit

    var body: some View {
        HStack(spacing: Look.Space.x4) {
            ForEach(0..<3) { index in
                if !reduceMotion {
                    // Core Animation breathes them, so a task doesn't redraw the notch every frame.
                    DotPulse(ink: lit == nil ? Look.capsuleInk : .white, lag: Double(index))
                        .frame(width: index == 1 ? 12 : 4, height: 4)
                        .mask(Capsule())
                } else {
                    Capsule().frame(width: index == 1 ? 12 : 4, height: 4)
                }
            }
        }
        .frame(width: Self.width)
        .accessibilityHidden(true)
    }
}

/// Morse with something to say: his dot on the left, the words, and him on the right, as around the camera.
struct MorseRow<Words: View>: View {
    /// He opened under the pointer: the two part from the middle to let the words in, and he reacts.
    var opens = false
    var spacing = Look.Space.x8
    let model: PillPanel.Model
    @ViewBuilder let words: Words
    @State private var apart = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let reduced = model.reduceOverride ?? reduceMotion
        let slow = PillPanel.slowdown
        let start: CGFloat = opens && !apart && !reduced ? 40 : 0
        HStack(spacing: spacing) {
            MorseDot().offset(x: start)
            // Once the two are clear of them: he never crosses the words.
            words.opacity(start == 0 ? 1 : 0)
                .animation(.easeOut(duration: 0.12 * slow).delay(0.07 * slow), value: start)
            DesktopCompanion(state: .awake, reduced: model.reduceOverride, greets: opens).offset(x: -start)
        }
        .onAppear { withAnimation(model.motion.shape?.animation) { apart = true } }
    }
}
