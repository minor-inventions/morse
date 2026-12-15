import SwiftUI

/// The expression and voice meter have different time scales. The audio
/// envelope must never cut short the spring that carries one pose into the next.
struct ControlMark: View {
    let display: ControlDisplay
    let palette: ControlPalette
    var pose: CompanionPose = .awake
    var floating = false
    var lookLeft = false
    var departing: ControlDisplay.Phase?
    var magnification: CGFloat = 1
    @Environment(\.reducedControlMotion) private var reduced

    var body: some View {
        let form = CompanionForm(phase: departing ?? display.phase, pose: pose, lookLeft: floating && lookLeft)
        let samples = reduced ? [] : display.levels.suffix(3)
        let levels = AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>(
            samples.first ?? 0, .init(samples.dropFirst().first ?? 0, samples.last ?? 0))
        CompanionMeter(
            animatableData: levels, form: form, palette: palette, floating: floating, reduced: reduced,
            magnification: magnification
        )
        .animation(reduced ? nil : .linear(duration: 0.078), value: levels)
        .frame(width: 38 * magnification, height: 32 * magnification)
        .accessibilityHidden(true)
    }
}

private struct CompanionMeter: View, Animatable {
    nonisolated var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>
    let form: CompanionForm
    let palette: ControlPalette
    let floating: Bool
    let reduced: Bool
    let magnification: CGFloat

    var body: some View {
        CompanionInk(animatableData: form, levels: animatableData, palette: palette, floating: floating)
            .frame(width: 58 * magnification, height: 44 * magnification)
            .animation(
                reduced
                    ? nil
                    : .spring(
                        duration: Look.Motion.settle + Look.Motion.swap, bounce: 0.11, blendDuration: Look.Motion.hover),
                value: form)
    }
}

private struct CompanionInk: View, Animatable {
    nonisolated var animatableData: CompanionForm
    let levels: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>
    let palette: ControlPalette
    let floating: Bool
    private var form: CompanionForm { animatableData }

    var body: some View {
        Canvas { context, size in
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: size.width / 58, y: size.height / 44)
            drawMark(context)
            drawFace(context)
        }
    }

    private func drawMark(_ context: GraphicsContext) {
        var context = context
        let point = form.center
        context.translateBy(x: point.x, y: point.y)
        context.rotate(by: .degrees(-12 * (form.glint + form.heart)))
        let ink = GraphicsContext.Shading.color(palette.ink.mix(with: palette.record, by: form.voice))
        // The two ends of the waveform flow back into the center stroke, or
        // peel away from it to make the little tail of a thought bubble.
        for side in [-1.0, 1.0] {
            let voice = form.voice
            let thought = form.thought
            let diameter = (side < 0 ? 3.4 : 2.0) * thought
            let energy = side < 0 ? levels.first : levels.second.second
            let width = diameter + 2.4 * voice
            let height = diameter + 6 * (1 + 0.68 * energy) * voice
            let x = side * 4.25 * voice + (side < 0 ? 1.25 : 4) * thought
            let y = (side < 0 ? 7.25 : 10.75) * thought
            let box = CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
            context.fill(Path(roundedRect: box, cornerRadius: width / 2), with: ink)
        }
        context.scaleBy(x: 1, y: 1 + levels.second.first * 0.57 * form.voice)
        let dot = CompanionDot(voice: form.voice, spark: form.glint, heart: form.heart)
        context.fill(dot.path(in: CGRect(x: -6, y: -7, width: 12, height: 14)), with: ink)
    }

    private func drawFace(_ context: GraphicsContext) {
        var context = context
        let head = form.head
        context.translateBy(x: head.midX, y: head.midY)
        context.rotate(by: .degrees(form.tilt))
        let box = head.offsetBy(dx: -head.midX, dy: -head.midY)
        let face = Path(roundedRect: box, cornerRadius: head.height / 2)
        if floating {
            // Leave a gap in the rim when the little dot meets the face.
            let contact = min(1, 5 * abs(form.fold - 0.5))
            context.stroke(face, with: .color(palette.surface), lineWidth: (2.5 + form.fold) * contact)
        }
        context.fill(face, with: .color(palette.ink))
        context.opacity *= max(0, 1 - 2.3 * form.fold)
        let gaze = form.gaze
        context.translateBy(x: gaze.x, y: gaze.y)
        for side in [-1.0, 1.0] {
            let quizzical = side > 0 ? form.asking : 0
            let awake = 1 - form.closed
            let smile = form.heart * awake
            let arc = smile + form.closed
            let halfWidth = 2.25 * arc * arc
            let halfHeight = (1.6 + 0.36 * (form.voice + form.glint) - 0.48 * quizzical) * (1 - arc) * (1 - arc)
            let x = side * (3.75 - form.fold)
            let y = -1.1 * quizzical + 1.2 * smile - 0.5 * form.closed
            var eye = Path()
            eye.move(to: CGPoint(x: x - halfWidth, y: y - halfHeight))
            eye.addQuadCurve(
                to: CGPoint(x: x + halfWidth, y: y + halfHeight),
                control: CGPoint(x: x, y: y + (1.8 * form.closed - 5 * smile) * arc))
            context.stroke(
                eye, with: .color(palette.surface), style: StrokeStyle(lineWidth: 2.6 - 0.8 * arc, lineCap: .round))
        }
    }
}

/// Four matching cubic segments let the dot become a stroke, glint or heart,
/// including when the next state arrives halfway through a transition.
private struct CompanionDot {
    var voice: CGFloat
    var spark: CGFloat
    var heart: CGFloat

    func path(in rect: CGRect) -> Path {
        func blend(_ dot: CGFloat, _ bar: CGFloat, _ glint: CGFloat, _ love: CGFloat) -> CGFloat {
            dot + (bar - dot) * voice + (glint - dot) * spark + (love - dot) * heart
        }
        let top = CGPoint(x: 0, y: blend(-4, -5.5, -6.8, -2))
        let first = CGPoint(x: blend(2.21, 0.66, 1, 1.75), y: blend(-4, -5.5, -2, -5.6))
        let second = CGPoint(x: blend(4, 1.2, 1.65, 5.5), y: blend(-2.21, -4.96, -1, -4.7))
        let upper = CGPoint(x: blend(4, 1.2, 6, 5.5), y: blend(0, -4.3, 0, -1.5))
        let lower = CGPoint(x: upper.x, y: upper.y + 8.6 * voice)
        let third = CGPoint(x: blend(4, 1.2, 1.65, 5.5), y: blend(2.21, 4.96, 1, 0.9))
        let fourth = CGPoint(x: blend(2.21, 0.66, 1, 2), y: blend(4, 5.5, 2, 3.4))
        let bottom = CGPoint(x: 0, y: blend(4, 5.5, 6.8, 4.8))
        func mirror(_ p: CGPoint) -> CGPoint { CGPoint(x: -p.x, y: p.y) }
        var path = Path()
        path.move(to: top)
        path.addCurve(to: upper, control1: first, control2: second)
        path.addLine(to: lower)
        path.addCurve(to: bottom, control1: third, control2: fourth)
        path.addCurve(to: mirror(lower), control1: mirror(fourth), control2: mirror(third))
        path.addLine(to: mirror(upper))
        path.addCurve(to: top, control1: mirror(second), control2: mirror(first))
        path.closeSubpath()
        return path.offsetBy(dx: rect.midX, dy: rect.midY)
    }
}

struct ControlWave: View {
    let display: ControlDisplay
    let palette: ControlPalette
    @Environment(\.reducedControlMotion) private var reduced

    var body: some View {
        let levels = display.levels
        HStack(spacing: Look.Space.x2) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule().frame(width: 2.5, height: 20)
                    .scaleEffect(y: reduced ? 0.3 : 0.14 + levels[index] * 0.86)
                    .opacity(reduced ? 0.75 : 0.45 + levels[index] * 0.55)
                    .animation(reduced ? nil : .linear(duration: 0.055), value: levels[index])
            }
        }
        .background {
            ControlLight(display: display, palette: palette, radius: 31)
                .scaleEffect(x: 2.25, y: 0.82)
                .opacity(0.58)
        }
        .accessibilityHidden(true)
    }
}
/// The same number appears beside a control and on its key in the bar.
struct ControlNumber: View {
    let value: Int
    var body: some View {
        Text(String(value)).font(Look.bodyStrong)
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(Look.accent, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.95), lineWidth: 1.5))
    }
}
struct ControlOutline: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Look.Radius.md, style: .continuous)
        shape.strokeBorder(.white.opacity(0.9), lineWidth: 4)
            .overlay(shape.inset(by: 1).strokeBorder(ControlPalette(dark: scheme == .dark).focus, lineWidth: 2))
            .accessibilityHidden(true)
    }
}
