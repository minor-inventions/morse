import SwiftUI

/// A quiet dot and a dash with eyes. The face follows the task, never the
/// pointer. A heart is reserved for a known result, even if a step ends early.
struct ControlMark: View {
    let display: ControlDisplay
    let palette: ControlPalette
    @Environment(\.reducedControlMotion) private var reduced

    private enum Expression {
        case resting, listening, thinking, found, reviewing, curious, happy
    }

    private var expression: Expression {
        switch display.phase {
        case .entry: .resting
        case .listening: .listening
        case .busy: .thinking
        case .point: .found
        case .review: .reviewing
        case .problem, .notice, .choosing, .checking: .curious
        case .success: .happy
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            dot.frame(width: 8, height: 20)
            face
        }
        .frame(width: 38, height: 32)
        .accessibilityHidden(true)
    }

    private var dot: some View {
        let listening = expression == .listening
        let lifted = expression == .happy || expression == .found
        let levels = listening && !reduced ? display.levels.suffix(3) : []
        let position: CGFloat =
            switch expression {
            case .found, .happy: -8
            case .thinking: -9
            case .curious: -3
            default: 0
            }
        return ZStack {
            // The dot stretches into the middle stroke. Its neighbours part
            // from behind it and follow the last three microphone samples.
            sideStroke(-4.25, level: levels.first ?? 0)
            sideStroke(4.25, level: levels.last ?? 0)
            CompanionDot(
                voice: listening ? 1 : 0, spark: expression == .found ? 1 : 0,
                heart: expression == .happy ? 1 : 0
            )
            .frame(width: 12, height: 14)
            .scaleEffect(y: 1 + (levels.dropFirst().first ?? 0) * 0.57)
        }
        .foregroundStyle(listening ? palette.record : palette.ink)
        .rotationEffect(.degrees(lifted ? -12 : 0))
        .offset(x: listening ? -1.75 : lifted ? -1 : 0, y: position)
        .animation(
            reduced
                ? nil
                : lifted
                    ? .spring(duration: 0.26, bounce: 0.16)
                    : .timingCurve(0.23, 1, 0.32, 1, duration: 0.16), value: expression
        )
        .animation(reduced ? nil : .linear(duration: 0.065), value: levels)
    }

    private func sideStroke(_ x: CGFloat, level: Double) -> some View {
        let listening = expression == .listening
        let thinking = expression == .thinking
        // The two strokes trail behind the rising dot like a small thought bubble.
        let size: CGFloat = x < 0 ? 3.4 : 2
        let thought = CGSize(width: x < 0 ? 1.25 : 4.0, height: x < 0 ? 7.25 : 10.75)
        return SideStroke(diameter: size, voice: listening ? 1 : 0)
            .frame(width: 4, height: 6)
            .scaleEffect(y: 1 + level * 0.68)
            .offset(thinking ? thought : CGSize(width: listening ? x : 0, height: 0))
            .opacity(listening || thinking ? 1 : 0)
    }

    private struct SideStroke: Shape {
        let diameter: CGFloat
        var voice: CGFloat
        var animatableData: CGFloat {
            get { voice }
            set { voice = newValue }
        }
        func path(in rect: CGRect) -> Path {
            let w = diameter + (2.4 - diameter) * voice
            let h = diameter + (rect.height - diameter) * voice
            let box = CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
            return Path(roundedRect: box, cornerRadius: w / 2)
        }
    }

    private var face: some View {
        let smile = expression == .happy
        let alert = expression == .listening || expression == .found
        let glance = expression == .curious || expression == .thinking
        let tilt: Double =
            switch expression {
            case .found, .happy: -7
            case .listening: -4
            case .curious: 8
            default: 0
            }
        return Capsule()
            .fill(palette.ink)
            .frame(width: 27, height: 20)
            .overlay {
                HStack(spacing: 3) {
                    ForEach(0..<2) { index in
                        Eye(smile: smile ? 1 : 0)
                            .stroke(palette.surface, style: .init(lineWidth: smile ? 1.85 : 2.6, lineCap: .round))
                            .frame(width: 4.5, height: 6)
                            .scaleEffect(y: alert ? 1.2 : expression == .curious && index == 1 ? 0.72 : 1)
                            .offset(y: expression == .curious && index == 1 ? -1.1 : 0)
                    }
                }
                .offset(
                    x: glance ? -1.5 : smile || alert ? 0 : expression == .reviewing ? 2.25 : 1.25,
                    y: glance || alert ? -1 : 0)
            }
            .rotationEffect(.degrees(tilt))
            .animation(reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.17), value: expression)
    }

    private struct Eye: Shape {
        var smile: CGFloat
        var animatableData: CGFloat {
            get { smile }
            set { smile = newValue }
        }
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: .init(x: rect.midX * (1 - smile), y: rect.midY - 1.6 + smile * 2.8))
            path.addQuadCurve(
                to: .init(x: rect.midX * (1 + smile), y: rect.midY + 1.6 - smile * 0.4),
                control: .init(x: rect.midX, y: rect.midY - smile * 3.8))
            return path
        }
    }
}

/// Four matching cubic segments let the dot become a stroke, glint or heart,
/// including when the next state arrives halfway through a transition.
private struct CompanionDot: Shape {
    var voice: CGFloat
    var spark: CGFloat
    var heart: CGFloat
    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(voice, .init(spark, heart)) }
        set { (voice, spark, heart) = (newValue.first, newValue.second.first, newValue.second.second) }
    }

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
        HStack(spacing: 2.5) {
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
        Text(String(value)).font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(Color(red: 0.12, green: 0.32, blue: 0.72), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.95), lineWidth: 1.5))
    }
}
struct ControlOutline: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        shape.strokeBorder(.white.opacity(0.9), lineWidth: 4)
            .overlay(shape.inset(by: 1).strokeBorder(ControlPalette(dark: scheme == .dark).focus, lineWidth: 2))
            .accessibilityHidden(true)
    }
}
