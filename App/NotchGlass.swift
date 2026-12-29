import MorseDictation
import MorseShell
import SwiftUI

/// The notch's shape for what it shows.
nonisolated struct NotchForm: Equatable, Sendable {
    var width: CGFloat
    var height: CGFloat
    var corner: CGFloat
    /// Solid black down to here, always past the camera. Below it the black thins into glass.
    var solid: CGFloat
    /// How much black is left at the bottom edge.
    var floor: CGFloat
    /// How far in from the edge the glass bends what's behind it.
    var bend: CGFloat
    /// The curve that joins each side to the top of the screen.
    var shoulder: CGFloat
    /// How much glass hangs below the last of the words.
    var apron: CGFloat = 0

    /// Room each side of the housing for the bars and the face.
    static let side = PillHousing.side
    static let cardWidth: CGFloat = 414
    /// Between the camera and what's written below it.
    static let gap: CGFloat = 2
    /// The hover list of waiting agents: its width and each line's height.
    static let agentsWidth: CGFloat = 320
    static let agentLine: CGFloat = 20
    /// The most any form needs below the housing, with the light around it.
    static let room = CGSize(width: 720, height: 640)

    /// `card`: how tall the conversation and its field are. `agents`: lines in the hover list
    /// while a coding agent waits, in place of the one line saying what a click does.
    init(_ face: NotchFace, _ housing: PillHousing, card: CGFloat = 0, agents: Int = 0) {
        let top = housing.rect.height, strip = housing.rect.width + 2 * Self.side
        /// A line or two under the camera, on black, with glass below them.
        func words(_ width: CGFloat, _ height: CGFloat) -> NotchForm {
            NotchForm(
                width: width, height: top + height + 34, corner: Look.Radius.xl, solid: top + height,
                floor: LitLens.floor,
                bend: LitLens.bend, shoulder: 10)
        }
        switch face {
        case .resting:
            // No deeper than the menu bar, so it covers nothing below it.
            let height = housing.out ? top : housing.camera ? housing.cutout : 0
            self.init(
                width: housing.out ? strip : housing.rect.width, height: height,
                corner: housing.corner,
                solid: height, floor: 1, bend: 1, shoulder: height > 0 ? housing.shoulder : 0)
        case .locked(_, explains: false):
            // As deep as the menu bar: it stays up while the app holds the keyboard.
            self.init(
                width: housing.rect.width + 60, height: top, corner: housing.corner, solid: top, floor: 1, bend: 1,
                shoulder: housing.shoulder)
        case .listening, .handsFree, .pasted, .assistant(.listening("")):
            self.init(
                width: strip, height: top + 30, corner: Look.Radius.xl, solid: top - 1, floor: LitLens.floor,
                bend: LitLens.bend,
                shoulder: 9)
        case .offer where agents > 0: self = words(max(strip, Self.agentsWidth), CGFloat(agents) * Self.agentLine)
        case .offer, .working, .cleaning: self = words(strip, 20)
        case .hint, .download, .assistant(.listening), .assistant(.working), .assistant(.ended):
            self = words(max(strip, 360), 20)
        case .locked, .assistant(.saying): self = words(max(strip, 380), 38)
        case .problem(let problem): self = words(problem.fix == nil ? 380 : Self.cardWidth, 38)
        case .assistant(.confirming): self = words(Self.cardWidth, 40)
        case .meeting(let meet) where !meet.opened:
            // It may be there for the whole call, so it covers nothing below the menu bar.
            self.init(
                width: strip, height: top, corner: housing.corner, solid: top, floor: 1, bend: 1,
                shoulder: housing.shoulder)
        case .meeting: self = words(Self.cardWidth, 40)
        case .copied:
            self.init(
                width: Self.cardWidth, height: top + 90, corner: Look.Radius.xl, solid: top + 32,
                floor: LitLens.floor, bend: LitLens.bend, shoulder: 13)
        case .chat(let pill):
            // Black behind every word. The glass rises behind the field, which is solid, or starts below
            // the last row while a run has none.
            let words = top + Self.gap + card, field = if case .chat = pill { true } else { false }
            let apron: CGFloat = field ? 12 : 8
            self.init(
                width: ChatCardGlass.width, height: words + apron, corner: 36,
                solid: max(top, words - (field ? 58 : 20)), floor: LitLens.floor, bend: LitLens.bend, shoulder: 13)
            self.apron = apron
        }
    }

    private init(
        width: CGFloat, height: CGFloat, corner: CGFloat, solid: CGFloat, floor: CGFloat, bend: CGFloat,
        shoulder: CGFloat
    ) {
        self.width = width
        self.height = height
        self.corner = corner
        self.solid = solid
        self.floor = floor
        self.bend = bend
        self.shoulder = shoulder
    }
}

/// What's behind the words: one piece of glass with a light in it.
struct NotchGlass: View {
    let form: NotchForm
    let scene: Lit.Scene
    /// The newest sound, 0...1.
    let sound: Double
    let motion: Animation?
    @Environment(\.lit) private var lit

    var body: some View {
        LitClock(scene: scene, sound: sound) { frame in
            NotchPane(form: form, frame: frame, plain: lit == nil).animation(motion, value: form)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Black that starts as the notch and thins downward into clear glass, with a soft light in it and around it.
/// The whole form interpolates together, so the glass and its black never drift apart in a spring.
private struct NotchPane: View, Animatable {
    var form: NotchForm
    let frame: LitFrame
    /// Reduce Transparency or Increase Contrast: black throughout, with a plain outline.
    let plain: Bool
    @Environment(\.lightMode) private var lightMode

    typealias Two = AnimatablePair<CGFloat, CGFloat>
    nonisolated var animatableData: AnimatablePair<AnimatablePair<Two, CGFloat>, AnimatablePair<Two, Two>> {
        get {
            .init(
                .init(.init(form.width, form.height), form.shoulder),
                .init(.init(form.corner, form.solid), .init(form.floor, form.bend)))
        }
        set {
            form.width = newValue.first.first.first
            form.height = max(0, newValue.first.first.second)
            form.shoulder = max(0, newValue.first.second)
            form.corner = max(1, newValue.second.first.first)
            form.solid = min(form.height, newValue.second.first.second)
            form.floor = min(1, max(0, newValue.second.second.first))
            form.bend = max(1, newValue.second.second.second)
        }
    }

    /// The shape continues this far above the screen, so only its lower corners show.
    private let over: CGFloat = 60

    /// In Light Mode a chat keeps less clear glass, and darker, at the bottom, so a bright window behind doesn't
    /// wash out the composer.
    private var light: CGFloat { lightMode ? min(1, max(0, (form.height - 160) / 120)) : 0 }
    private var floor: CGFloat { min(1, form.floor + LitLens.lightChat * light) }
    private var solid: CGFloat { min(form.height, form.solid + LitLens.lightDrop * light) }

    var body: some View {
        let shell = RoundedRectangle(cornerRadius: form.corner, style: .continuous)
        ZStack(alignment: .top) {
            ZStack {
                if !plain, form.floor < 0.99 { LitLens(corner: form.corner, bend: form.bend) }
                // Plain shapes, not a shader: a shader's picture lands a frame late and slides off the glass.
                // The light can be late, because it has no edge.
                shell.fill(
                    plain
                        ? AnyShapeStyle(.black)
                        : AnyShapeStyle(LitLens.smoke(from: solid + over, in: form.height + over, to: floor)))
                if plain { shell.strokeBorder(.white.opacity(0.65 * min(1, 2 * (1 - form.floor))), lineWidth: 1) }
            }
            .frame(width: form.width, height: form.height + over)
            .offset(y: -over)
            .frame(width: form.width, height: form.height, alignment: .top)
            if !plain {
                LitGlow(
                    size: CGSize(width: form.width, height: form.height), rise: over, corner: form.corner,
                    solid: solid, lit: form.floor < 0.99 ? frame.mood.awake : 0, away: 150, frame: frame)
            }
        }
        .frame(width: form.width, height: form.height, alignment: .top)
        .overlay(alignment: .top) {
            NotchShoulders(radius: form.shoulder).fill(.black)
                .frame(width: form.width + 2 * form.shoulder, height: form.shoulder)
        }
    }
}

/// The two small curves where the notch meets the top of the screen. The sides stay straight.
private struct NotchShoulders: Shape {
    let radius: CGFloat

    nonisolated func path(in rect: CGRect) -> Path {
        Path { path in
            guard radius > 0.1 else { return }
            for (side, out) in [(rect.minX + radius, CGFloat(-1)), (rect.maxX - radius, 1)] {
                // Half a point under the body, so no hairline of desktop shows at the join.
                path.move(to: CGPoint(x: side - out * 0.5, y: 0))
                path.addLine(to: CGPoint(x: side + out * radius, y: 0))
                path.addCurve(
                    to: CGPoint(x: side, y: radius), control1: CGPoint(x: side + out * radius * 0.4, y: 0),
                    control2: CGPoint(x: side, y: radius * 0.4))
                path.addLine(to: CGPoint(x: side - out * 0.5, y: radius))
                path.closeSubpath()
            }
        }
    }
}
