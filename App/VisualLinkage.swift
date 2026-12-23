import MorseShell
import MorseVisuals
import SwiftUI

extension ScenePen {
    func linkage(
        _ scene: VisualScene, _ v: Double, _ time: Double, _ focus: Int?, _ edits: VisualPartEdits,
        _ reveal: VisualReveal.Step?
    ) {
        func fade(_ start: Double, _ end: Double) -> Double {
            reveal?.progress(start, end) ?? 1
        }
        func faded(_ amount: Double) -> Self {
            var pen = self
            pen.g.opacity *= amount
            return pen
        }
        func crankStart(_ i: Int) -> Double {
            switch i {
            case 0: 0.44
            case 1: 0.25
            default: 0
            }
        }
        func styled(_ i: Int) -> Self {
            var pen = self
            pen.g.opacity = edits.styles[i]?.opacity ?? 1
            if scene.kind == .crank, let reveal {
                let start = crankStart(i)
                pen.g.opacity *= reveal.progress(start, start + 0.32)
                if i == 3 { pen.g.translateBy(x: 20 * (1 - reveal.progress(0, 0.32)), y: 0) }
            }
            return pen
        }
        func tint(_ i: Int, _ fallback: Color) -> Color {
            guard let code = edits.styles[i]?.color, let rgb = Int(code, radix: 16) else { return fallback }
            return Look.Artwork.rgb(rgb)
        }
        let a = time * Double.pi / 3 + v * Double.pi / 180
        for i in 0..<30 { line([Double(i) * 24, 0, Double(i) * 24, 360], sky.opacity(0.07), 1) }
        for i in 0..<15 { line([0, Double(i) * 24, 720, Double(i) * 24], sky.opacity(0.07), 1) }
        switch scene.kind {
        case .assembly:
            let parts = scene.parts ?? []
            let step = min(118, 550 / Double(parts.count - 1)) * (0.65 + v * 0.0035)
            faded(fade(0, 0.18)).metal(
                Path(roundedRect: CGRect(x: 42, y: 169, width: 636, height: 22), cornerRadius: Look.Radius.md))
            for (i, p) in parts.enumerated() {
                let x = 360 + step * (Double(i) - Double(parts.count - 1) / 2), r = p.radius * 77
                let c: Color =
                    switch p.finish {
                    case .copper: gold;
                    case .teal: mint;  // guard-ok: Part.Finish case from the assembly schema.
                    case .graphite: .gray;
                    default: sky
                    }
                let start = reveal?.arrival(index: i, count: parts.count) ?? 0
                let amount = fade(start, start + 0.32)
                var part = faded(amount)
                part.g.translateBy(x: (x - 360) * 0.12 * (1 - amount), y: 0)
                part.metal(
                    Path(
                        roundedRect: CGRect(x: x - 12, y: 180 - r, width: 24, height: 2 * r),
                        cornerRadius: Look.Radius.sm))
                var pen = part
                pen.g.translateBy(x: x + 12, y: 180)
                pen.g.scaleBy(x: 0.31, y: 1)
                pen.dot(0, 0, r, c)
                pen.dot(0, 0, r * 0.9, Color.black.opacity(0.72))
                if p.shape != .ring {
                    pen.g.rotate(by: .radians(a))
                    let count = p.count ?? 12
                    for _ in 0..<(p.shape == .rotor || p.shape == .gear ? count : 1) {
                        pen.line([0, 0, r * 0.93, 0], c, 5)
                        pen.g.rotate(by: .radians(2 * Double.pi / Double(count)))
                    }
                }
                pen.dot(0, 0, 12, c)
                if let reveal {
                    var outline = Path(
                        ellipseIn: CGRect(x: x + 12 - r * 0.31, y: 180 - r, width: 0.62 * r, height: 2 * r))
                    outline.closeSubpath()
                    part.trace(outline, reveal.progress(start, start + 0.4))
                }
                faded(fade(start + 0.21, start + 0.42)).label(
                    p.label, x, i % 2 == 0 ? 32 : 327, min(16, step * 2 / Double(p.label.count + 1)),
                    focus == i ? mint : .white)
            }
        case .gears:
            let teeth = scene.values ?? [12, 36]
            let scale = min(300 / (teeth.reduce(0, +)), 112 / (teeth.max() ?? 1))
            var x = 360 - teeth.reduce(0, +) * scale
            for (i, angle) in Mechanism.gears(a, teeth: teeth).enumerated() {
                let n = teeth[i], r = n * scale, c = tint(i, i % 2 == 0 ? mint : gold)
                x += r
                let start = reveal?.arrival(index: i, count: teeth.count) ?? 0
                var pen = styled(i)
                pen.g.opacity *= fade(start, start + 0.31)
                pen.g.translateBy(x: x, y: 178)
                pen.g.rotate(by: .radians(angle))
                var p = [Double]()
                for j in 0..<Int(n) {
                    for k in [-0.5, -0.32, -0.18, 0.18, 0.32] {
                        let t = (Double(j) + k) * 2 * Double.pi / n, d = r + (abs(k) < 0.2 ? 1.45 : -1.65) * scale
                        p += [d * cos(t), d * sin(t)]
                    }
                }
                let outline = pen.path(p)
                pen.metal(outline)
                if scene.highlight == i || focus == i { pen.g.stroke(pen.path(p), with: .color(gold), lineWidth: 5) }
                pen.dot(0, 0, r * 0.64, .black.opacity(0.7))
                pen.line([0, 0, r * 0.7, 0], c, 4)
                pen.dot(0, 0, r * 0.24, c)
                if let reveal { pen.trace(outline, reveal.progress(start, start + 0.4)) }
                var caption = styled(i)
                caption.g.opacity *= fade(start + 0.21, start + 0.42)
                caption.label("\(Int(n))T", x, 318, 15, c)
                x += r
            }
            faded(fade(0.58, 0.92)).label(
                "Driver  →  Output     ·     \(Int(teeth[0])) : \(Int(teeth.last ?? 1))", 360, 28)
        default:
            let r = scene.values?.first ?? 74
            let pose = Mechanism.crank(a, radius: r, length: scene.values?.last ?? 260)
            let x = 165 + pose.x, y = 177 + pose.y, p = 165 + pose.piston
            styled(0).dot(165, 177, 120, sky.opacity(0.32))
            styled(0).dot(165, 177, 110, Look.Artwork.graphite)
            for i in 0..<8 {
                let b = a + Double(i) * Double.pi / 4
                styled(0).line([165, 177, 165 + 104 * cos(b), 177 + 104 * sin(b)], tint(0, sky.opacity(0.23)), 15)
            }
            styled(0).line([165 - pose.x, 177 - pose.y, x, y], mint.opacity(0.7), 39)
            styled(0).dot(165, 177, 17, .gray)
            styled(3).box(309, 113, 310, 128, .black.opacity(0.4))
            for h in [90.0, 241] {
                styled(3).box(309, h, 320, 23, tint(3, sky.opacity(0.26)))
                for i in 0..<39 {
                    let xx = 310 + Double(i) * 8; styled(3).line([xx, h + 22, xx + 9, h + 1], sky.opacity(0.5), 1)
                }
            }
            styled(2).metal(
                Path(roundedRect: CGRect(x: p - 39, y: 118, width: 91, height: 118), cornerRadius: Look.Radius.sm))
            if edits.styles[2]?.color != nil { styled(2).box(p - 39, 118, 91, 118, tint(2, sky).opacity(0.8)) }
            for k in [28.0, 38, 48] { styled(2).line([p + k, 119, p + k, 235], .black.opacity(0.8), 5) }
            let rod = scene.highlight == 1 ? gold : sky
            styled(1).line([x, y, p, 177], rod, 28)
            styled(1).line(
                [x, y, p, 177], tint(1, scene.highlight == 1 ? Look.Artwork.rod : Look.Artwork.graphite.opacity(0.55)),
                12)
            for (u, w) in [(x, y), (p, 177)] {
                styled(1).dot(u, w, 22, rod); styled(1).dot(u, w, 17, .black)
                styled(1).metal(Path(ellipseIn: CGRect(x: u - 13, y: w - 13, width: 26, height: 26)))
            }
            if let reveal {
                let piston = Path(
                    roundedRect: CGRect(x: p - 39, y: 118, width: 91, height: 118), cornerRadius: Look.Radius.sm)
                trace(piston, reveal.progress(0, 0.26))
                trace(path([p, 177, x, y, 165, 177, 285, 177]), reveal.progress(0.26, 0.55))
                trace(Path(ellipseIn: CGRect(x: 45, y: 57, width: 240, height: 240)), reveal.progress(0.55, 0.95))
            }
            let highlight = faded(fade(0.76, 0.95))
            switch scene.highlight.flatMap({ edits.styles[$0]?.opacity == 0 ? nil : $0 }) {
            case 0:
                highlight.g.stroke(
                    Path(ellipseIn: CGRect(x: 45, y: 57, width: 240, height: 240)), with: .color(gold), lineWidth: 5)
            case 1: highlight.line([x, y, p, 177], gold, 10)
            case 2:
                highlight.g.stroke(
                    Path(roundedRect: CGRect(x: p - 39, y: 118, width: 91, height: 118), cornerRadius: Look.Radius.sm),
                    with: .color(gold), lineWidth: 6)
            case 3:
                highlight.g.stroke(
                    Path(CGRect(x: 309, y: 90, width: 320, height: 174)), with: .color(gold), lineWidth: 5)
            default: break
            }
            func caption(_ i: Int) -> Self {
                var pen = styled(i)
                let start = crankStart(i)
                pen.g.opacity *= fade(start + 0.25, start + 0.51)
                return pen
            }
            caption(0).label("Flywheel", 137, 28, 18, focus == 0 ? mint : .white)
            caption(3).label("Cylinder", 529, 57)
            caption(3).line([529, 72, 529, 90], sky, 1)
            caption(1).line([261, 307, (x + p) / 2, (y + 177) / 2 + 10], rod, 1)
            caption(1).label("Connecting rod", 261, 326, 17, focus == 1 ? mint : rod)
            caption(2).line([525, 307, p + 21, 222], sky, 1)
            caption(2).label("Piston", 525, 326, 17, focus == 2 ? mint : .white)
        }
    }

    private func trace(_ path: Path, _ progress: Double) {
        guard progress > 0, progress < 1 else { return }
        let segment = path.trimmedPath(from: max(0, progress - 0.36), to: progress)
        guard let tip = segment.currentPoint else { return }
        var pen = self
        pen.g.opacity *= min(1, (1 - progress) * 6)
        pen.g.stroke(
            segment, with: .color(Look.visualLine), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        pen.g.fill(
            Path(ellipseIn: CGRect(x: tip.x - 22, y: tip.y - 22, width: 44, height: 44)),
            with: .radialGradient(
                Gradient(colors: [Look.visualLine.opacity(0.85), .clear]), center: tip, startRadius: 0, endRadius: 22))
        pen.dot(tip.x, tip.y, 5, .white)
    }
}
