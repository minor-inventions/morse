import MorseVisuals
import SwiftUI

typealias VisualScene = MorseVisuals.Scene

struct SceneSurface: View {
    let scene: VisualScene
    let value: Double
    let animate: Bool
    let frame: VisualFrame
    var reveal: VisualReveal = .immediate

    var body: some View {
        if animate && frame.paused == nil && scene.hasMotion && scene.kind != .generated {
            TimelineView(.animation(minimumInterval: 1 / 24)) { time in
                canvas(frame.seconds(time.date))
            }
        } else {
            canvas(frame.paused ?? 0)
        }
    }

    func canvas(_ t: Double) -> some View {
        Canvas { context, _ in
            var foreground = context
            if let image = frame.image, image.size.width > 0, image.size.height > 0 {
                let scale = min(340 / image.size.width, 360 / image.size.height)
                let width = image.size.width * scale, height = image.size.height * scale
                context.draw(
                    Image(nsImage: image),
                    in: CGRect(x: (340 - width) / 2, y: (360 - height) / 2, width: width, height: height))
                foreground.translateBy(x: 350, y: 90)
                foreground.scaleBy(x: 0.5, y: 0.5)
            }
            let pen = ScenePen(g: foreground)
            switch scene.kind {
            case .generated:
                if let data = scene.preview, let image = NSImage(data: data) {
                    context.draw(Image(nsImage: image), in: CGRect(x: 0, y: 0, width: 720, height: 360))
                }
            case .crank, .gears, .assembly:
                let assembling = reveal == .assembly && animate && frame.paused == nil && t < reveal.duration
                let step = assembling ? VisualReveal.Step(elapsed: t) : nil
                pen.linkage(scene, value, frame.edits.linkageTime(step?.poseTime ?? t), frame.focus, frame.edits, step)
            case .pendulum, .orbit, .spring, .wheel, .bounce: pen.mechanics(scene, value, t)
            case .canvas: if let d = scene.document { pen.layers(d, value, t, frame, scene.highlight) }
            case .jazz: pen.poster(scene, Int(value))
            case .engine: pen.engine(frame.guide.map { $0 + 1 } ?? Int(value), t)
            case .solar: pen.solar(value, scene.highlight)
            case .growth: pen.growth(value)
            case .airfoil: pen.airfoil(value, t, scene.highlight != nil, frame.guide)
            case .studio: pen.studio(value)
            case .art: pen.art(scene, value, t, frame)
            case .flight: pen.flight(value, t, frame.guide)
            case .bars, .line: pen.chart(scene, Int(value) - 1)
            case .arcs: pen.stars(value)
            case .scale: pen.scale(scene, value)
            case .rhythm: pen.rhythm(scene, Int(value))
            case .comparison: pen.compare(scene.labels ?? [])
            }
        }.frame(width: 720, height: 360).clipped()
    }
}

struct ScenePen {
    var g: GraphicsContext
    var mint: Color { Look.Artwork.sea }
    let gold = Look.Artwork.gold
    func label(_ s: String, _ x: Double, _ y: Double, _ size: Double = 18, _ c: Color = .white, bold: Bool = false) {
        g.draw(
            Text(verbatim: s).font(Look.Artwork.font(size, weight: bold ? .bold : .medium))
                .foregroundColor(c), at: CGPoint(x: x, y: y))
    }
    func path(_ p: [Double]) -> Path {
        var path = Path()
        for i in stride(from: 0, to: p.count - 1, by: 2) {
            let pt = CGPoint(x: p[i], y: p[i + 1])
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        return path
    }
    func line(_ p: [Double], _ c: Color, _ w: Double = 2) {
        g.stroke(path(p), with: .color(c), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
    }
    func fill(_ p: [Double], _ c: Color) { g.fill(path(p), with: .color(c)) }
    func dot(_ x: Double, _ y: Double, _ r: Double, _ c: Color) {
        g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(c))
    }
    func art(_ scene: VisualScene, _ v: Double, _ t: Double, _ frame: VisualFrame) {
        let names = scene.objectNames
        let index = frame.focus ?? scene.highlight
        let active = index.flatMap { names.indices.contains($0) ? names[$0].lowercased() : nil }
        let indices = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($0.element.lowercased(), $0.offset) })
        for m in scene.marks ?? [] {
            let style = m.part.flatMap { indices[$0.lowercased()] }.flatMap { frame.edits.styles[$0] }
            if style?.opacity == 0 { continue }
            var pen = self
            pen.g.translateBy(x: (m.dx ?? 0) * v / 100, y: (m.dy ?? 0) * v / 100)
            let rgb = Int(style?.color ?? String(m.color.dropFirst()), radix: 16) ?? 0
            let c = frame.tint(
                Color(
                    red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255))
            pen.g.opacity = style?.opacity ?? 1
            if m.pulse == true { pen.g.opacity *= 0.75 + 0.25 * cos((style?.time(t) ?? t) * 3) }
            let p = m.p
            if let active, m.part?.lowercased() == active {
                let path = Path(m.outline(at: 0))
                pen.g.stroke(path, with: .color(frame.focus == nil ? gold : mint), lineWidth: (m.width ?? 1) + 6)
            }
            switch m.shape {
            case .rect, .oval:
                let r = CGRect(x: p[0], y: p[1], width: p[2], height: p[3])
                pen.g.fill(m.shape == .rect ? Path(r) : Path(ellipseIn: r), with: .color(c))
            case .polygon: pen.fill(p, c)
            case .stroke: pen.line(p, c, m.width ?? 2)
            case .text: pen.label(m.text ?? "", p[0], p[1], p[2], c, bold: p[2] >= 28)
            }
        }
    }
    func chart(_ scene: VisualScene, _ selected: Int) {
        guard let v = scene.values, let l = scene.labels else { return }
        let lo = min(0, v.min() ?? 0), hi = max(0, v.max() ?? 0)
        let step = 640 / Double(v.count)
        func y(_ n: Double) -> Double { 285 - 220 * (n - lo) / (hi == lo ? 1 : hi - lo) }
        var points = [Double]()
        for i in 0...4 {
            let n = lo + (hi - lo) * Double(i) / 4
            line([40, y(n), 680, y(n)], .white.opacity(0.15), 1)
        }
        line([40, y(0), 680, y(0)], .white.opacity(0.5))
        for i in v.indices {
            let x = 40 + (Double(i) + 0.5) * step
            let c = i == (scene.highlight ?? selected) ? gold : (i == selected ? sky : mint)
            let h = y(v[i])
            if scene.kind == .bars {
                let r = CGRect(x: x - step * 0.29, y: min(h, y(0)), width: step * 0.58, height: abs(h - y(0)))
                g.fill(Path(roundedRect: r, cornerRadius: Look.Radius.sm), with: .color(c))
            } else {
                points += [x, h]
                dot(x, h, i == selected ? 7 : 4, c)
            }
            if i == scene.highlight {
                g.stroke(
                    Path(ellipseIn: CGRect(x: x - 11, y: h - 11, width: 22, height: 22)), with: .color(gold),
                    lineWidth: 3)
            }
            if v.count <= 9 || i == selected || i == scene.highlight {
                label(v[i].formatted(), x, h + (v[i] < 0 ? 17 : -19), 18, c)
                label(String(l[i].prefix(max(3, Int(step / 10)))), x, 327, 16, .white)
            }
        }
        if scene.kind == .line { line(points, mint, 3) }
    }
    func scale(_ scene: VisualScene, _ count: Double) {
        guard let l = scene.labels else { return }
        label(count.formatted(), 154, 155, 86, mint, bold: true)
        label(l[0], 154, 223, 24)
        line([297, 48, 297, 312], .white.opacity(0.16))
        let quantities = scene.scaled(count)
        for (i, n) in quantities.enumerated() {
            let y = 180 + (Double(i) - Double(quantities.count - 1) / 2) * 55
            label(l[i + 1], 422, y, 18)
            label(n.formatted(.number.precision(.fractionLength(0...2))), 598, y, 26, gold, bold: true)
        }
    }
    func rhythm(_ scene: VisualScene, _ step: Int) {
        label("Pulse \(step) of \(scene.beats)", 360, 55, 26, .white, bold: true)
        for (row, n) in (scene.values ?? []).enumerated() {
            let c = row == 0 ? mint : gold
            let y = 148.0 + Double(row) * 88
            label(row == 0 ? "Left" : "Right", 62, y, 20, c)
            let dx = 560 / Double(scene.beats)
            for i in 0..<scene.beats {
                let x = 110 + (Double(i) + 0.5) * dx
                let hit = i % (scene.beats / Int(n)) == 0
                dot(x, y, min(dx * 0.34, hit ? 17 : 5), hit ? c : .white.opacity(0.25))
                if i + 1 == step {
                    g.stroke(
                        Path(ellipseIn: CGRect(x: x - 23, y: y - 23, width: 46, height: 46)), with: .color(.white),
                        lineWidth: 2)
                    if hit { label("Clap", x, y + 39, 15, c) }
                }
            }
        }
    }
    func compare(_ l: [String]) {
        guard l.count == 2 else { return }
        line([360, 48, 360, 312], .white.opacity(0.18))
        for i in 0...1 {
            let color = i == 0 ? gold : mint
            let x = 180.0 + 360 * Double(i)
            label(i == 0 ? "Original" : "Revised", x, 58, 19, color)
            let words = l[i].split(separator: " "), other = l[1 - i].split(separator: " ")
            var text = AttributedString()
            for (j, word) in words.enumerated() {
                var part = AttributedString(String(word) + " ")
                part.foregroundColor = other.indices.contains(j) && other[j] == word ? .white : color
                text.append(part)
            }
            let resolved = g.resolve(Text(text).font(Look.Artwork.font(l[i].count > 50 ? 17 : 26, weight: .semibold)))
            let h = resolved.measure(in: CGSize(width: 304, height: 240)).height
            g.draw(resolved, in: CGRect(x: x - 152, y: 195 - h / 2, width: 304, height: h + 2))
        }
    }
    func stars(_ minutes: Double) {
        let center = CGPoint(x: 325, y: 162)
        for i in 1...240 {
            let r = sqrt(Double(i)) * 27, a = Double(i) * 2.39996
            var arc = Path()
            arc.addArc(
                center: center, radius: r, startAngle: .radians(a), endAngle: .radians(a + minutes * Double.pi / 720),
                clockwise: false)
            g.stroke(arc, with: .color((i % 6 == 0 ? gold : mint).opacity(0.65)), lineWidth: 1.5)
            dot(center.x + r * cos(a), center.y + r * sin(a), 1.5, .white)
        }
        fill(
            [0, 330, 110, 274, 217, 319, 354, 285, 410, 311, 570, 260, 720, 320, 720, 360, 0, 360], Look.Artwork.night)
        label("\(minutes.formatted()) min   ·   \((minutes/4).formatted())°", 360, 334, 18)
    }
}
