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

    /// Room each side of the housing for the bars and the face.
    static let side: CGFloat = 56
    static let cardWidth: CGFloat = 414
    /// Between the camera and what's written below it.
    static let gap: CGFloat = 2
    /// The most any form needs below the housing, with its shadow.
    static let room = CGSize(width: 520, height: 520)

    /// `card`: how tall the conversation and its field are.
    init(_ face: NotchFace, _ housing: PillHousing, card: CGFloat = 0) {
        let top = housing.rect.height, strip = housing.rect.width + 2 * Self.side
        /// A line or two under the camera, on black, with glass below them.
        func words(_ width: CGFloat, _ height: CGFloat) -> NotchForm {
            NotchForm(
                width: width, height: top + height + 26, corner: 27, solid: top + height, floor: 0.30, bend: 11,
                shoulder: 10)
        }
        switch face {
        case .resting:
            // Exactly the camera, or tucked above the edge on a screen without one.
            let height = housing.camera ? top : 0
            self.init(
                width: housing.rect.width, height: height, corner: 9, solid: height, floor: 1, bend: 1, shoulder: 0)
        case .locked(_, explains: false):
            // As deep as the camera: it stays up while the app holds the keyboard.
            self.init(
                width: housing.rect.width + 60, height: top, corner: 11, solid: top, floor: 1, bend: 1, shoulder: 6)
        case .listening, .handsFree, .working, .pasted, .assistant(.listening("")):
            self.init(
                width: strip, height: top + 22, corner: 23, solid: top - 1, floor: 0.30, bend: 11, shoulder: 9)
        case .offer, .cleaning: self = words(strip, 20)
        case .hint, .download, .assistant(.listening), .assistant(.working), .assistant(.ended):
            self = words(max(strip, 360), 20)
        case .locked, .assistant(.saying): self = words(max(strip, 380), 38)
        case .problem(let problem): self = words(problem.fix == nil ? 380 : Self.cardWidth, 38)
        case .assistant(.confirming), .assistant(.live): self = words(Self.cardWidth, 40)
        case .copied:
            self.init(
                width: Self.cardWidth, height: top + 82, corner: 34, solid: top + 32, floor: 0.30, bend: 20,
                shoulder: 13)
        case .chat(let pill):
            // Black behind every word. The glass starts halfway down the field, or below the last
            // row while a run has none.
            let height = top + Self.gap + card, field = if case .chat = pill { true } else { false }
            self.init(
                width: ChatCardGlass.width, height: height, corner: 34,
                solid: max(top, height - (field ? 44 : 20)), floor: 0.42, bend: 20, shoulder: 13)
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

/// Black that starts as the notch and thins downward into clear glass. The whole form
/// interpolates together, so the glass and its black never drift apart in a spring.
struct NotchGlass: View, Animatable {
    var form: NotchForm
    /// Reduce Transparency or Increase Contrast: black throughout, with a plain outline.
    let opaque: Bool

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

    var body: some View {
        let shell = RoundedRectangle(cornerRadius: form.corner, style: .continuous)
        let glass = 1 - form.floor
        ZStack {
            if !opaque {
                if #available(macOS 26, *) {
                    ChatLens(radius: form.corner, profile: LensProfile.notch(bend: form.bend), fluid: true)
                        .environment(\.appearsActive, true)
                } else {
                    shell.fill(.thinMaterial)
                }
            }
            // Plain shapes, not a shader: a shader's picture lands a frame late and slides off the glass.
            shell.fill(opaque ? AnyShapeStyle(.black) : AnyShapeStyle(fall(.black, from: 1, to: form.floor)))
            // The glass's thickness: a soft shade inside the lit edge, so it still reads on a white page.
            shell.inset(by: 2.5).strokeBorder(fall(.black, from: 0, to: 0.22 * glass), lineWidth: 2.5)
                .blur(radius: 1.6).clipShape(shell)
            // Light gathers along the bottom and is gone before the sides turn straight.
            shell.strokeBorder(fall(.white, from: 0, to: 0.8 * glass), lineWidth: 3).blur(radius: 2).clipShape(shell)
            shell.strokeBorder(fall(.white, from: 0, to: min(1, 1.25 * glass)), lineWidth: 1)
                .mask {
                    LinearGradient(
                        colors: [.white.opacity(0.5), .white, .white.opacity(0.5)], startPoint: .leading,
                        endPoint: .trailing)
                }
        }
        .background {
            shell.fill(.black.opacity(0.22 * glass)).blur(radius: 12).offset(y: 6)
                .overlay { shell.fill(.black).blendMode(.destinationOut) }.compositingGroup()
        }
        .frame(width: form.width, height: form.height + over)
        .offset(y: -over)
        .frame(width: form.width, height: form.height, alignment: .top)
        .overlay(alignment: .top) {
            NotchShoulders(radius: form.shoulder).fill(.black)
                .frame(width: form.width + 2 * form.shoulder, height: form.shoulder)
        }
        .accessibilityHidden(true)
    }

    /// From the end of the solid black to the bottom edge, eased so neither end shows a line.
    private func fall(_ color: Color, from: CGFloat, to: CGFloat) -> LinearGradient {
        let top = (form.solid + over) / (form.height + over)
        return LinearGradient(
            stops: (0...12).map { step in
                let along = CGFloat(step) / 12, eased = min(1, along * 1.1)
                return .init(
                    color: color.opacity(from + (to - from) * eased * eased * (3 - 2 * eased)),
                    location: top + (1 - top) * along)
            }, startPoint: .top, endPoint: .bottom)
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
