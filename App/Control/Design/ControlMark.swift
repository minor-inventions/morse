import SwiftUI

/// Morse's dot and dash. The dot shows microphone activity. Two little
/// cutouts in the dash look towards the task, then smile when it's done.
struct ControlMark: View {
    let phase: ControlDisplay.Phase
    let palette: ControlPalette
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var smile: Bool { phase == .success || phase == .point }
    private var attention: Bool { phase == .listening || phase == .busy }

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            Circle()
                .fill(phase == .listening ? palette.record : palette.ink)
                .frame(width: 8, height: 8)
                .offset(y: smile && !reduced ? -3 : 0)
            Capsule()
                .fill(palette.ink)
                .frame(width: 27, height: 20)
                .overlay {
                    HStack(spacing: smile ? 3.5 : 4.5) {
                        ForEach(0..<2) { _ in
                            if smile {
                                EyeArc().stroke(palette.surface, style: .init(lineWidth: 1.85, lineCap: .round))
                                    .frame(width: 4.5, height: 2.5)
                            } else {
                                Capsule().fill(palette.surface)
                                    .frame(width: 2.6, height: 5.75)
                                    .scaleEffect(y: attention ? 1.23 : 1)
                            }
                        }
                    }
                    .offset(x: attention || reduced ? 0 : 1.25, y: attention && !reduced ? -1 : 0)
                }
                .rotationEffect(.degrees(reduced ? 0 : smile ? -7 : attention ? -4 : 0))
        }
        .frame(width: 38, height: 32)
        .animation(reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.18), value: smile)
        .animation(reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.14), value: attention)
        .accessibilityHidden(true)
    }

    private struct EyeArc: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: .init(x: 0, y: rect.maxY))
            path.addQuadCurve(to: .init(x: rect.maxX, y: rect.maxY), control: .init(x: rect.midX, y: -rect.height))
            return path
        }
    }
}

struct ControlWave: View {
    let display: ControlDisplay
    let palette: ControlPalette
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let levels = display.levels
        HStack(spacing: 2.5) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule().frame(width: 2.5, height: 20)
                    .scaleEffect(y: reduced ? 0.3 : 0.14 + levels[index] * 0.86)
                    .opacity(0.45 + levels[index] * 0.55)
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
