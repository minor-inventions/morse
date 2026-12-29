import MorseShell
import SwiftUI

/// The light behind the notch or the pill, from the top of the glass down, with pixels that light outward as you
/// speak. White, until a finished task turns it
/// green or a problem amber, like the mark and Morse.
struct LitGlow: View {
    let size: CGSize
    /// How far the glass goes on above the top.
    var rise: CGFloat = 0
    let corner: CGFloat
    /// Solid black down to here.
    let solid: CGFloat
    /// How much of the light there is, 0...1.
    let lit: Double
    /// How far from the glass it can get.
    let away: CGFloat
    /// And over it, for glass that floats.
    var above: CGFloat = 0
    let frame: LitFrame
    @Environment(\.displayScale) private var scale

    var body: some View {
        let mood = frame.mood
        let room = CGSize(width: size.width + 2 * away, height: size.height + away + above)
        Rectangle()
            .colorEffect(
                ShaderLibrary.lit_glow(
                    .float2(room), .float(above), .float2(size), .float(rise), .float(corner), .float(solid),
                    .float(frame.voice), .float4(mood.listening, mood.working, mood.finished, mood.trouble),
                    .float(lit), .float(scale))
            )
            .frame(width: room.width, height: room.height)
            .offset(y: -above)
    }
}

/// Clear glass, and the black in front of it.
struct LitLens: View {
    /// How much black is left at the bottom of the glass: enough to see where it is.
    nonisolated static let floor: CGFloat = 0.5
    /// How much darker the bottom of a chat stays in Light Mode, where a bright window behind would wash out the
    /// composer.
    nonisolated static let lightChat: CGFloat = 0.3
    /// How much lower the clear glass, and the light resting in it, starts in a Light Mode chat.
    nonisolated static let lightDrop: CGFloat = 24
    /// How far in the glass bends what's behind it.
    nonisolated static let bend: CGFloat = 12

    let corner: CGFloat
    let bend: CGFloat
    var melt: CGFloat = 0
    /// How far in melting glass bends what's under it.
    var reach: CGFloat = 34

    var body: some View {
        if #available(macOS 26, *) {
            ChatLens(radius: corner, profile: LensProfile.melting(melt, bend: bend, reach: reach))
                .environment(\.appearsActive, true)
        } else {
            RoundedRectangle(cornerRadius: corner, style: .continuous).fill(.thinMaterial)
        }
    }

    /// Black down to where the words end, then thinning, eased so neither end shows a line.
    static func smoke(_ top: CGFloat = 1, from solid: CGFloat, in height: CGFloat, to floor: CGFloat) -> LinearGradient
    {
        let start = solid / height
        return LinearGradient(
            stops: (0...12).map { step in
                let along = CGFloat(step) / 12
                return .init(
                    color: .black.opacity(top - (top - floor) * along * along * (3 - 2 * along)),
                    location: start + (1 - start) * along)
            }, startPoint: .top, endPoint: .bottom)
    }
}

/// Hands the light what Morse is doing and how loud you are, crossing over when either changes. It holds no clock:
/// nothing redraws it while neither changes, so a chat left open, or a pause in a task, costs nothing.
struct LitClock<Content: View>: View {
    let scene: Lit.Scene
    /// The newest sound, 0...1.
    let sound: Double
    @ViewBuilder let content: (LitFrame) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var voice = 0.0
    @State private var tone = Tone()

    var body: some View {
        let mood = scene.mood, still = reduceMotion
        let turn: Animation? = still ? nil : .easeInOut(duration: Look.Motion.settle)
        Crossing(mood: tone.painted(mood), voice: still ? 0 : voice, still: still, content: content)
            // Innermost wins: a change of mood crosses over in its own time, even as a voice moves.
            .animation(tone.fresh ? nil : turn, value: tone)
            .animation(turn, value: mood)
            .animation(still ? nil : .linear(duration: PillLight.sample), value: voice)
            .onChange(of: mood, initial: true) {
                let next = scene.light.tone(mood)
                tone = Tone(finished: next.finished, trouble: next.trouble, fresh: next.fresh)
            }
            .onChange(of: sound) { hear() }
            .onChange(of: mood.listening) { hear() }
            // Until it has caught up, listen again as often as the levels come; then stop.
            .task(id: voice) {
                guard !still, voice > 0 || sound * mood.listening > 0 else { return }
                try? await Task.sleep(for: .seconds(PillLight.sample))
                if !Task.isCancelled { hear() }
            }
    }

    private func hear() {
        guard !reduceMotion else { return }
        voice = scene.light.hear(scene.mood.listening * sound, at: .now)
    }

    private struct Tone: Equatable {
        var finished = 0.0, trouble = 0.0
        /// Opening from rest: no crossing over from the color it last closed with.
        var fresh = false

        func painted(_ mood: PillMood) -> PillMood {
            var mood = mood
            (mood.finished, mood.trouble) = (finished, trouble)
            return mood
        }
    }

    private struct Crossing: View, Animatable {
        var mood: PillMood
        var voice: Double
        let still: Bool
        let content: (LitFrame) -> Content

        typealias Two = AnimatablePair<Double, Double>
        nonisolated var animatableData: AnimatablePair<AnimatablePair<Two, Two>, Two> {
            get {
                .init(
                    .init(.init(mood.awake, mood.listening), .init(mood.working, voice)),
                    .init(mood.finished, mood.trouble))
            }
            set {
                (mood.awake, mood.listening) = (newValue.first.first.first, newValue.first.first.second)
                (mood.working, voice) = (newValue.first.second.first, newValue.first.second.second)
                (mood.finished, mood.trouble) = (newValue.second.first, newValue.second.second)
            }
        }

        var body: some View { content(LitFrame(mood: mood, voice: voice, still: still)) }
    }
}

/// One frame of the light.
struct LitFrame {
    /// Part of the way to what Morse is doing, with the color the light shows.
    let mood: PillMood
    /// The voice as the light follows it, 0...1.
    let voice: Double
    /// Reduce Motion.
    let still: Bool
}
