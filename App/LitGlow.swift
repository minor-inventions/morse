import MorseShell
import SwiftUI

/// The light behind the notch or the pill, from the top of the glass down. White, until a finished task turns it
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

    var body: some View {
        let mood = frame.mood, color = frame.light.color(frame.meant, lit: lit, still: frame.still)
        let room = CGSize(width: size.width + 2 * away, height: size.height + away + above)
        Rectangle()
            .colorEffect(
                ShaderLibrary.lit_glow(
                    .float2(room), .float(above), .float2(size), .float(rise), .float(corner), .float(solid),
                    .float(frame.time),
                    .float(frame.since), .float(frame.voice),
                    .float4(mood.listening, mood.working, color.finished, color.trouble), .float(lit))
            )
            .frame(width: room.width, height: room.height)
            .offset(y: -above)
    }
}

/// Clear glass, and the black in front of it.
struct LitLens: View {
    /// How much black is left at the bottom of the glass: enough to see where it is.
    nonisolated static let floor: CGFloat = 0.5
    /// How far in the glass bends what's behind it.
    nonisolated static let bend: CGFloat = 12

    let corner: CGFloat
    let bend: CGFloat

    var body: some View {
        if #available(macOS 26, *) {
            ChatLens(radius: corner, profile: LensProfile.notch(bend: bend))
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

/// Moves the light for as long as something is going on. It stands still a moment after, so a chat left open
/// costs nothing.
struct LitClock<Content: View>: View {
    let scene: Lit.Scene
    /// The newest sound, 0...1.
    let sound: Double
    @ViewBuilder let content: (LitFrame) -> Content
    @Environment(\.lit) private var lit
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false

    var body: some View {
        let mood = scene.mood, light = scene.light
        TimelineView(
            .animation(
                minimumInterval: 1.0 / 30,
                paused: reduceMotion || lit == nil || mood.awake == 0 || (settled && !mood.busy))
        ) { tick in
            let _ = light.sound = mood.listening * sound
            let _ = light.advance(to: tick.date)
            Crossing(mood: mood, meant: mood, light: light, still: reduceMotion, content: content)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: mood)
        }
        .onChange(of: mood) { light.change() }
        .task(id: mood) {
            settled = false
            // Long enough for a color to arrive and the last swell to pass.
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { settled = true }
        }
    }

    private struct Crossing: View, Animatable {
        var mood: PillMood
        let meant: PillMood
        let light: PillLight
        let still: Bool
        let content: (LitFrame) -> Content

        typealias Two = AnimatablePair<Double, Double>
        nonisolated var animatableData: AnimatablePair<Two, Double> {
            get { .init(.init(mood.awake, mood.listening), mood.working) }
            set {
                (mood.awake, mood.listening, mood.working) = (
                    newValue.first.first, newValue.first.second, newValue.second
                )
            }
        }

        var body: some View { content(LitFrame(mood: mood, meant: meant, light: light, still: still)) }
    }
}

/// One frame of the light.
@MainActor struct LitFrame {
    /// Part of the way to `meant`.
    let mood: PillMood
    let meant: PillMood
    let light: PillLight
    let still: Bool

    var voice: Double { still ? 0 : light.voice }
    var time: Double { still ? 40 : light.time }
    var since: Double { still ? 99 : light.since }
}
