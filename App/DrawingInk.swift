import MorseShell
import SwiftUI

/// One clock per visible placeholder. No changes to the transcript during animation.
struct DrawingInk: View {
    let draft: DrawingDraft
    let reduced: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: reduced ? 1 : 1 / 30)) { _ in
            let elapsed = ContinuousClock.now - draft.started
            let hint = DrawingHint(elapsed: elapsed, checking: draft.checks > 0)
            let parts = elapsed.components
            let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
            let time = 2.5 + (reduced ? 0 : seconds)
            let center = reduced ? 0.5 : seconds.truncatingRemainder(dividingBy: 2.1) - 0.45
            GeometryReader { proxy in
                let height = proxy.size.height
                ZStack {
                    Canvas { context, size in
                        Self.wash(&context, size, time * 0.67)
                    }
                    Canvas { context, size in
                        Self.pen(&context, size, time)
                    }
                    .offset(y: hint == .silent ? 0 : -height * 0.10)
                    Text(hint == .checking ? "Checking the drawing…" : "Drawing…")
                        .font(Look.detailLabel)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.white.opacity(0.72), .white, .white.opacity(0.72)],
                                startPoint: UnitPoint(x: center - 0.35, y: 0.5),
                                endPoint: UnitPoint(x: center + 0.35, y: 0.5))
                        )
                        .opacity(hint == .silent ? 0 : 1)
                        .offset(y: height * 0.26)
                }
                .animation(reduced ? nil : .easeInOut(duration: 0.6), value: hint == .silent)
            }
        }
    }

    private static func wash(_ context: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let rect = Path(CGRect(origin: .zero, size: size))
        context.fill(rect, with: .color(Look.drawingGround))
        func bloom(_ color: Color, _ x: Double, _ y: Double) {
            context.fill(
                rect,
                with: .radialGradient(
                    Gradient(colors: [color.opacity(0.72), color.opacity(0.24), color.opacity(0)]),
                    center: CGPoint(x: x * size.width, y: y * size.height),
                    startRadius: 0, endRadius: size.width * 0.64))
        }
        bloom(Look.drawingDusk, 0.5 + 0.48 * sin(t + 1.8), 0.5 + 0.54 * cos(t))
        bloom(Look.drawingSky, 0.5 + 0.5 * cos(t), 0.5 + 0.55 * sin(t * 1.3))
        context.fill(
            rect,
            with: .radialGradient(
                Gradient(colors: [.black.opacity(0.48), .clear]),
                center: CGPoint(x: size.width / 2, y: size.height * 0.68), startRadius: 0, endRadius: size.width * 0.52)
        )
    }

    private static func pen(_ context: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        context.scaleBy(x: size.width / 400, y: size.height / 214)
        let phase = t * 1.72
        func point(_ k: Double) -> CGPoint {
            CGPoint(
                x: 200 + 83 * sin(k) + 11 * sin(3 * k + t * 0.76),
                y: 107 + 29 * sin(2 * k + 0.5 * sin(t)) + 10 * cos(3 * k - t * 0.67))
        }
        let ink = Look.visualLine
        var tail = point(phase - 2 * .pi)
        for index in 1...96 {
            let u = Double(index) / 96
            let next = point(phase + (u - 1) * 2 * .pi)
            var path = Path()
            path.move(to: tail)
            path.addLine(to: next)
            context.stroke(
                path, with: .color(ink.opacity(0.08 + 0.92 * u * u)),
                style: StrokeStyle(lineWidth: 0.8 + 1.8 * u, lineCap: .round))
            tail = next
        }
        func dot(_ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: tail.x - radius, y: tail.y - radius, width: 2 * radius, height: 2 * radius))
        }
        context.fill(
            dot(24),
            with: .radialGradient(
                Gradient(colors: [ink.opacity(0.75), ink.opacity(0)]),
                center: tail, startRadius: 0, endRadius: 24))
        context.fill(dot(3), with: .color(.white))
    }
}
