import MorseShell
import SwiftUI

extension EnvironmentValues {
    /// What Morse is doing and the light that shows it, for whatever is drawn in light and glass. Nil with Reduce
    /// Transparency or Increase Contrast, and the same controls are plain.
    @Entry var lit: Lit.Scene?
}

/// What the notch, the pill and their chat are made of.
///
/// Glass is dark on top, clearing toward the bottom, where the light and its pixels rest.
/// Ink is white. How much of either glows says what a thing is: still, pressable or alive.
/// All of it is white, except that a finished task is green and a problem amber, everywhere at once.
enum Lit {
    struct Scene: Equatable {
        let mood: PillMood
        let light: PillLight

        nonisolated static func == (a: Scene, b: Scene) -> Bool { a.mood == b.mood && a.light === b.light }
    }

    enum Tone {
        case calm, done, trouble

        /// The color a glow leaves on the black around it. `lit_light` holds the full ramp.
        var glow: Color {
            switch self {
            case .calm: Color(red: 0.84, green: 0.90, blue: 1)  // guard-ok: matches Lit.metal
            case .done: Color(red: 0.20, green: 0.85, blue: 0.65)  // guard-ok: matches Lit.metal
            case .trouble: Color(red: 1, green: 0.50, blue: 0.30)  // guard-ok: matches Lit.metal
            }
        }
        /// For words and symbols that carry the color themselves.
        var ink: Color {
            switch self {
            case .calm: Look.capsuleInk
            case .done: Color(red: 0.36, green: 0.92, blue: 0.72)  // guard-ok: matches Lit.metal
            case .trouble: Color(red: 1, green: 0.62, blue: 0.40)  // guard-ok: matches Lit.metal
            }
        }
        fileprivate var mood: Shader.Argument { .float4(0, 0, self == .done ? 1 : 0, self == .trouble ? 1 : 0) }
    }

    enum Level: Double {
        /// Read it: a bubble, a date.
        case still = 0
        /// Press it.
        case press = 1
        /// The one thing to press next.
        case ready = 1.25
        /// Morse, and a voice.
        case alive = 1.6
    }

    /// Where you write isn't glass: nothing shows through it.
    static let field = Color(red: 0.104, green: 0.114, blue: 0.13)  // guard-ok: only this field has it
}

extension View {
    /// Glass behind this, or `plain`.
    func litGlass(
        _ corner: CGFloat, _ level: Lit.Level = .still, _ tone: Lit.Tone = .calm,
        @ViewBuilder else plain: () -> some View
    ) -> some View {
        background(LitOr(lit: LitGlass(corner: corner, level: level, tone: tone), plain: plain()))
    }

    /// A button with words, brighter the more it's what to press next.
    func litButton(_ level: Lit.Level = .press) -> some View {
        litInk(level, else: level == .ready ? Look.capsule : Look.capsuleInk)
            .padding(.horizontal, Look.Space.x12).padding(.vertical, Look.Space.x6)
            .litGlass(Look.Space.x16, level) {
                Capsule().fill(Look.capsuleInk.opacity(level == .ready ? 1 : level == .press ? 0.16 : 0.08))
            }
    }

    /// White, with the glow its level calls for, or `plain`.
    func litInk(_ level: Lit.Level = .still, _ tone: Lit.Tone = .calm, else plain: Color) -> some View {
        modifier(LitInk(level: level, tone: tone, plain: plain))
    }
}

private struct LitOr<Glass: View, Plain: View>: View {
    let lit: Glass
    let plain: Plain
    @Environment(\.lit) private var scene

    var body: some View { if scene != nil { lit } else { plain } }
}

private struct LitInk: ViewModifier {
    let level: Lit.Level
    let tone: Lit.Tone
    let plain: Color
    @Environment(\.lit) private var scene

    func body(content: Content) -> some View {
        let on = scene != nil
        content.foregroundStyle(on ? .white : plain)
            .shadow(color: tone.glow.opacity(on ? level.rawValue * 0.20 : 0), radius: on ? 4 : 0)
    }
}

struct LitGlass: View {
    let corner: CGFloat
    var level = Lit.Level.still
    var tone = Lit.Tone.calm
    /// How far along it the light has come. The more there is, the sooner it acts.
    var fill = 1.0

    var body: some View {
        // Full means the front, which is soft, is past the far end.
        let power = level.rawValue, mood = tone.mood
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .visualEffect { [fill] view, area in
                view.colorEffect(
                    ShaderLibrary.lit_piece(.float2(area.size), .float(power), .float(fill), mood))
            }
            .background { if level != .still { LitHalo(corner: corner, tone: tone).opacity(fill) } }
            .accessibilityHidden(true)
    }
}

/// The little that gets out under a lit piece.
private struct LitHalo: View {
    let corner: CGFloat
    let tone: Lit.Tone

    var body: some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous).fill(tone.glow.opacity(tone == .calm ? 0.07 : 0.14))
            .blur(radius: 9)
            .offset(y: 5)
    }
}

/// How it went, or why Morse can't hear.
struct PillBadge: View {
    enum Kind { case lock, problem, done, failed, stopped }

    let badge: Kind
    @Environment(\.lit) private var lit

    var body: some View {
        if lit != nil {
            switch badge {
            case .lock: LitBadge(symbol: "lock.fill", level: .still, tone: .calm)
            case .problem, .failed: LitBadge(symbol: "exclamationmark", level: .press, tone: .trouble)
            case .done: LitBadge(symbol: "checkmark", level: .press, tone: .done)
            case .stopped: LitBadge(symbol: "stop.fill", level: .still, tone: .calm)
            }
        } else {
            let (name, color): (String, Color) =
                switch badge {
                case .lock: ("lock.fill", .white.opacity(0.8))
                case .problem: ("exclamationmark.circle.fill", Lit.Tone.trouble.ink)
                case .done: ("checkmark.circle.fill", Lit.Tone.done.ink)
                case .failed: ("exclamationmark.circle.fill", Lit.Tone.trouble.ink)
                case .stopped: ("stop.circle.fill", .white.opacity(0.7))
                }
            Image(systemName: name).font(Look.bodyMedium).foregroundStyle(color)
        }
    }
}

/// One symbol in ink on a round piece of glass.
private struct LitBadge: View {
    let symbol: String
    let level: Lit.Level
    let tone: Lit.Tone

    var body: some View {
        Image(systemName: symbol).font(.system(size: 9, weight: .bold))  // guard-ok: fits an 18 pt badge
            .litInk(level, tone, else: .white)
            .frame(width: 18, height: 18)
            .background { LitGlass(corner: 9, level: level, tone: tone) }
    }
}

/// A voice across a field: it opens from the middle, and settles into dots with a light moving through
/// them while Morse writes it down.
struct LitTrace: View {
    let levels: [Double]
    let listening: Bool
    let still: Bool
    @State private var eased = Eased()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { tick in
            let time = tick.date.timeIntervalSinceReferenceDate
            let (heard, busy) = eased.follow(levels, listening: listening, at: time, still: still)
            Canvas { context, size in
                guard heard.count > 1 else { return }
                let count = max(3, Int(size.width / 5.5) | 1), last = Double(heard.count - 1)
                let light = (time / 1.8).truncatingRemainder(dividingBy: 1) * 1.7 - 0.25
                for i in 0..<count {
                    let across = Double(i) / Double(count - 1), out = abs(2 * across - 1)
                    // The newest sound is in the middle and moves out to both ends.
                    let at = (1 - out) * last, j = min(Int(at), heard.count - 2)
                    let level = heard[j] + (heard[j + 1] - heard[j]) * (at - Double(j))
                    let tall = 3 + level * 22 * (0.25 + 0.75 * cos(out * .pi / 2))
                    let rest = still ? 0.6 : 0.32 + 0.68 * exp(-pow((out - light) / 0.22, 2))
                    let bar = CGRect(x: across * (size.width - 3), y: (size.height - tall) / 2, width: 3, height: tall)
                    context.fill(
                        Path(roundedRect: bar, cornerRadius: bar.width / 2),
                        with: .color(.white.opacity(1 + (rest - 1) * busy)))
                }
            }
        }
        .litInk(.alive, else: .white)
        .allowsHitTesting(false)
        .accessibilityLabel(listening ? "Listening" : "Transcribing")
    }

    /// The microphone's samples arrive in steps; the bars don't.
    @MainActor private final class Eased {
        private var levels: [Double] = [], busy = 0.0, last: Double?

        func follow(_ heard: [Double], listening: Bool, at time: Double, still: Bool) -> ([Double], Double) {
            let gone = min(0.1, max(0, time - (last ?? time))), goal = listening ? 0.0 : 1
            let heard = heard.map { listening ? still ? 0.42 : min(1, max(0, $0)) : 0 }
            last = time
            if still || levels.count != heard.count {
                (levels, busy) = (heard, goal)
            } else {
                for i in levels.indices { levels[i] += (heard[i] - levels[i]) * (1 - exp(-gone / 0.07)) }
                busy += (goal - busy) * (1 - exp(-gone / 0.18))
            }
            return (levels, busy)
        }
    }
}

/// Morse, so full of light that he's white. His eyes are the black behind him.
struct LitMorse: ViewModifier {
    /// The height he was asked to draw at.
    let height: CGFloat
    @Environment(\.lit) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let scene {
            let mood = scene.mood, light = scene.light
            let head = CGSize(width: height * 25 / 18.5, height: height)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || !mood.busy)) { tick in
                let _ = light.advance(to: tick.date)
                content.modifier(
                    Glass(
                        finished: mood.finished, trouble: mood.trouble, awake: mood.awake,
                        voice: reduceMotion ? 0 : light.voice, mood: mood, head: head,
                        time: reduceMotion ? 0 : light.time)
                )
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: PillLight.turn), value: [mood.finished, mood.trouble])
            }
        } else {
            content
        }
    }

    private struct Glass: ViewModifier, Animatable {
        nonisolated var finished: Double
        nonisolated var trouble: Double
        /// At rest there's hardly any black around him for a glow to fall on.
        let awake: Double
        let voice: Double
        let mood: PillMood
        let head: CGSize
        let time: Double

        nonisolated var animatableData: AnimatablePair<Double, Double> {
            get { .init(finished, trouble) }
            set { (finished, trouble) = (newValue.first, newValue.second) }
        }

        func body(content: Content) -> some View {
            content
                .padding(8)
                .visualEffect { [head, time, voice, mood, finished, trouble] view, area in
                    view.layerEffect(
                        ShaderLibrary.lit_morse(
                            .float2(area.size), .float2(head), .float(time), .float(voice),
                            .float4(mood.listening, mood.working, finished, trouble)),
                        maxSampleOffset: .zero)
                }
                .padding(-8)
                .background {
                    ZStack {
                        LitHalo(corner: head.height / 2, tone: .calm).opacity(1 - max(finished, trouble))
                        LitHalo(corner: head.height / 2, tone: .done).opacity(finished)
                        LitHalo(corner: head.height / 2, tone: .trouble).opacity(trouble)
                    }
                    .frame(width: head.width, height: head.height)
                    .opacity(awake)
                }
        }
    }
}
