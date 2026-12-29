import MorseShell
import SwiftUI

extension EnvironmentValues {
    /// What Morse is doing and the light that shows it, for whatever is drawn in light and glass. Nil with Reduce
    /// Transparency or Increase Contrast, and the same controls are plain.
    @Entry var lit: Lit.Scene?
    /// The Mac is in Light Mode, so the windows behind are likely bright. Read before the notch and pill force their
    /// own dark look.
    @Entry var lightMode = false
}

extension View {
    /// Tells the glass inside whether the Mac is in Light Mode, before a forced dark look hides it.
    func readsLightMode() -> some View { modifier(LightModeReader()) }
}

private struct LightModeReader: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View { content.environment(\.lightMode, scheme == .light) }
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
    enum Kind { case lock, problem, done, failed, stopped, question }

    let badge: Kind
    @Environment(\.lit) private var lit

    var body: some View {
        if lit != nil {
            switch badge {
            case .lock: LitBadge(symbol: "lock.fill", level: .still, tone: .calm)
            case .problem, .failed: LitBadge(symbol: "exclamationmark", level: .press, tone: .trouble)
            case .done: LitBadge(symbol: "checkmark", level: .press, tone: .done)
            case .stopped: LitBadge(symbol: "stop.fill", level: .still, tone: .calm)
            case .question: LitBadge(symbol: "questionmark", level: .press, tone: .calm)
            }
        } else {
            let (name, color): (String, Color) =
                switch badge {
                case .lock: ("lock.fill", .white.opacity(0.8))
                case .problem: ("exclamationmark.circle.fill", Lit.Tone.trouble.ink)
                case .done: ("checkmark.circle.fill", Lit.Tone.done.ink)
                case .failed: ("exclamationmark.circle.fill", Lit.Tone.trouble.ink)
                case .stopped: ("stop.circle.fill", .white.opacity(0.7))
                case .question: ("questionmark.circle.fill", .white)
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
///
/// Moving, it's Core Animation layers (`LitTraceBars`): SwiftUI only hands over each new level, so the
/// pill isn't laid out and drawn again 30 times a second. Still, it's one drawing.
struct LitTrace: View {
    let levels: [Double]
    let listening: Bool
    let still: Bool

    var body: some View {
        Group {
            if still {
                Canvas { context, size in
                    let heard = levels.map { _ in listening ? 0.42 : 0 }
                    for bar in Self.bars(heard, in: size) {
                        context.fill(
                            Path(roundedRect: bar.rect, cornerRadius: bar.rect.width / 2),
                            with: .color(.white.opacity(listening ? 1 : 0.6)))
                    }
                }
            } else {
                LitTraceBars(levels: levels, listening: listening)
            }
        }
        .litInk(.alive, else: .white)
        .allowsHitTesting(false)
        .accessibilityLabel(listening ? "Listening" : "Transcribing")
    }

    struct Bar {
        let rect: CGRect
        /// How far from the middle, 0 to 1: the light passes through by this.
        let out: Double
    }

    /// The newest sound is in the middle and moves out to both ends.
    nonisolated static func bars(_ heard: [Double], in size: CGSize) -> [Bar] {
        guard heard.count > 1 else { return [] }
        let count = max(3, Int(size.width / 5.5) | 1), last = Double(heard.count - 1)
        return (0..<count).map { i in
            let across = Double(i) / Double(count - 1), out = abs(2 * across - 1)
            let at = (1 - out) * last, j = min(Int(at), heard.count - 2)
            let level = heard[j] + (heard[j + 1] - heard[j]) * (at - Double(j))
            let tall = 3 + level * 22 * (0.25 + 0.75 * cos(out * .pi / 2))
            return Bar(
                rect: CGRect(x: across * (size.width - 3), y: (size.height - tall) / 2, width: 3, height: tall),
                out: out)
        }
    }

    /// While Morse writes it down, how lit a dot this far out is at `time`: a light moves out from the
    /// middle every 1.8 s.
    nonisolated static func rest(out: Double, at time: Double) -> Double {
        let light = (time / 1.8).truncatingRemainder(dividingBy: 1) * 1.7 - 0.25
        return 0.32 + 0.68 * exp(-pow((out - light) / 0.22, 2))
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
            let mood = scene.mood
            content.modifier(
                Glass(
                    finished: mood.finished, trouble: mood.trouble, awake: mood.awake, mood: mood,
                    head: CGSize(width: height * 25 / 18.5, height: height))
            )
            .animation(
                reduceMotion ? nil : .easeInOut(duration: Look.Motion.settle), value: [mood.finished, mood.trouble])
        } else {
            content
        }
    }

    private struct Glass: ViewModifier, Animatable {
        nonisolated var finished: Double
        nonisolated var trouble: Double
        /// At rest there's hardly any black around him for a glow to fall on.
        let awake: Double
        let mood: PillMood
        let head: CGSize

        nonisolated var animatableData: AnimatablePair<Double, Double> {
            get { .init(finished, trouble) }
            set { (finished, trouble) = (newValue.first, newValue.second) }
        }

        func body(content: Content) -> some View {
            content
                .padding(8)
                .visualEffect { [head, mood, finished, trouble] view, area in
                    view.layerEffect(
                        ShaderLibrary.lit_morse(
                            .float2(area.size), .float2(head),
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
