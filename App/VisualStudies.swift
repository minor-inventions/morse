import MorseVisuals
import SwiftUI

extension ScenePen {
    var sky: Color { Look.Artwork.sky }
    func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: Color, _ radius: Double = 3) {
        g.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius), with: .color(color))
    }
    func metal(_ p: Path) {
        let b = p.boundingRect
        g.fill(
            p,
            with: .linearGradient(
                Gradient(colors: [.white, sky.opacity(0.8), .gray, .white.opacity(0.86)]),
                startPoint: CGPoint(x: b.midX, y: b.minY), endPoint: CGPoint(x: b.midX, y: b.maxY)))
    }
    func stream(_ path: Path, _ c: Color, _ t: Double) {
        g.stroke(path, with: .color(c.opacity(0.24)), lineWidth: 1.3)
        g.stroke(
            path, with: .color(c),
            style: StrokeStyle(
                lineWidth: 2.6, lineCap: .round, dash: [2, 19], dashPhase: -(t.truncatingRemainder(dividingBy: 3)) * 42)
        )
    }
    func airfoil(_ v: Double, _ t: Double, _ highlight: Bool, _ guide: Int?) {
        for i in 0...10 {
            let y = 51 + Double(i) * 23
            let k = exp(-abs(Double(i) - 5.5) / 4)
            let h = y + (i < 6 ? -80 : 59) * k
            var p = Path()
            p.move(to: CGPoint(x: 0, y: y))
            p.addCurve(
                to: CGPoint(x: 305, y: h), control1: CGPoint(x: 170, y: y), control2: CGPoint(x: 177, y: h - v * 3 * k))
            p.addCurve(
                to: CGPoint(x: 720, y: y + v * 5 * k), control1: CGPoint(x: 433, y: h + v * 3 * k),
                control2: CGPoint(x: 535, y: y + v * 4 * k))
            var air = self
            if guide == 1 { air.g.opacity = 0.25 }
            if guide == 0 { air.g.stroke(p, with: .color(sky.opacity(0.55)), lineWidth: 3) }
            air.stream(p, i < 6 ? sky : mint, t)
        }
        var wing = Path()
        wing.move(to: CGPoint(x: 189, y: 171))
        wing.addCurve(to: CGPoint(x: 542, y: 186), control1: CGPoint(x: 200, y: 114), control2: CGPoint(x: 351, y: 132))
        wing.addQuadCurve(to: CGPoint(x: 226, y: 197), control: CGPoint(x: 372, y: 176))
        wing.addQuadCurve(to: CGPoint(x: 189, y: 171), control: CGPoint(x: 183, y: 200))
        var section = self
        section.g.translateBy(x: 355, y: 177)
        section.g.rotate(by: .degrees(v))
        section.g.translateBy(x: -355, y: -177)
        section.metal(wing)
        if highlight || guide == 2 { section.g.stroke(wing, with: .color(gold), lineWidth: 5) }
        section.line([194, 180, 533, 185], .black.opacity(0.4), 1)
        let y = 93 - v * 4
        line([330, 134, 330, y], mint, guide == 1 ? 9 : 4)
        fill([320, y, 340, y, 330, y - 15], mint)
        box(301, y - 42, 58, 27, Look.visualSurface.opacity(0.94), 7)
        label("Lift", 330, y - 28, guide == 1 ? 24 : 18, mint, bold: guide == 1)
        label("Airflow  →", 84, 25, 17, sky)
        label("Downwash", 609, 333, 17, mint)
        label("Wing cross-section", 147, 330)
        line([195, 190, 138, 302, 77, 302], .white, 1)
    }
    func engine(_ stage: Int, _ t: Double) {
        let xs = [141.0, 295, 435, 545]
        for (i, s) in ["Fan", "Compressor", "Combustor", "Turbine"].enumerated() {
            let active = i + 1 == stage
            if active { box(xs[i] - 56, 43, 112, 270, mint.opacity(0.07), 14) }
            label(s, xs[i], 24, 16, active ? mint : .white, bold: active)
        }
        for sign in [-1.0, 1] {
            var pen = self
            pen.g.translateBy(x: 0, y: 180)
            pen.g.scaleBy(x: 1, y: sign)
            var shell = Path()
            shell.move(to: CGPoint(x: 101, y: 100))
            shell.addQuadCurve(to: CGPoint(x: 119, y: 130), control: CGPoint(x: 74, y: 122))
            shell.addQuadCurve(to: CGPoint(x: 481, y: 84), control: CGPoint(x: 214, y: 143))
            shell.addQuadCurve(to: CGPoint(x: 101, y: 100), control: CGPoint(x: 298, y: 87))
            pen.metal(shell)
            for j in 0..<4 {
                let i = Double(j)
                pen.stream(path([0, 64 + i * 11, 170, 78 + i * 9, 323, 72 + i * 8, 720, 44 + i * 10]), sky, t)
            }
            pen.metal(path([184, 58, 240, 77, 315, 74, 521, 60, 638, 42, 350, 47]))
            pen.metal(path([62, 0, 128, 28, 346, 34, 447, 17, 568, 20, 654, 0]))
            pen.fill([134, 12, 114, 104, 141, 104, 161, 11], stage == 1 ? mint : sky)
            for j in 0..<9 {
                let x = 215 + Double(j) * 18, h = 65 - Double(j) * 3
                pen.fill([x, 23, x - 13, h, x - 2, h, x + 14, 23], stage == 2 ? mint : sky)
            }
            pen.fill(
                [380, 38, 402, 27, 440, 26, 507, 37, 424, 48], stage == 3 ? Look.Artwork.flame : gold.opacity(0.7))
            for j in 0..<4 {
                let x = 511 + Double(j) * 20
                pen.fill([x, 15, x + 10, 45, x + 22, 45, x + 14, 15], stage == 4 ? mint : sky)
            }
            pen.stream(path([594, 31, 720, 39]), gold, t)
        }
        line([115, 180, 595, 180], .white, 4)
        label("Bypass air", 133, 339, 16, sky)
        label("Exhaust  →", 615, 328, 16, gold)
    }
    func solar(_ day: Double, _ highlight: Int?) {
        for i in 0..<180 {
            let j = Double(i)
            dot(
                (j * 137.51).truncatingRemainder(dividingBy: 720), (j * j * 0.517).truncatingRemainder(dividingBy: 350),
                Double(i % 4) * 0.26 + 0.25, .white.opacity(0.5))
        }
        for (i, n) in ["Mercury", "Venus", "Earth", "Mars"].enumerated() {
            let r = [65.0, 113, 174, 246][i],
                a = day * 2 * Double.pi / [88.0, 224.7, 365.25, 687][i] + Double(i) * 1.52
            let c: [Color] = [.gray, gold, sky, Look.Artwork.flame]
            g.stroke(
                Path(ellipseIn: CGRect(x: 295 - r, y: 174 - r * 0.604, width: r * 2, height: r * 1.208)),
                with: .color(c[i].opacity(0.4)))
            let x = 295 + r * cos(a), y = 174 + r * 0.604 * sin(a)
            if i == highlight {
                g.stroke(
                    Path(ellipseIn: CGRect(x: x - 16, y: y - 16, width: 32, height: 32)), with: .color(gold),
                    lineWidth: 3)
            }
            dot(x, y, 7 + Double(i), c[i])
            dot(x - 2, y - 2, 3, .white.opacity(0.4))
            label(n, 624, 94 + Double(i) * 54, 17, c[i])
        }
        dot(295, 174, 43, gold.opacity(0.1))
        dot(295, 174, 31, gold.opacity(0.2))
        dot(295, 174, 24, gold)
        label("Illustrative scale", 600, 323, 14, .gray)
    }
    func growth(_ amount: Double) {
        func balance(_ year: Double) -> Double { amount * (pow(1.005, 12 * year) - 1) / 0.005 }
        for i in 0...4 {
            let y = 287 - Double(i) * 55
            line([75, y, 656, y], .white.opacity(0.15), 1)
            label(i == 4 ? "$1m" : "\(i*250)k", 38, y, 14)
        }
        for delay in [0.0, 10] {
            let c = delay == 0 ? mint : gold
            var points = [Double]()
            for j in 0...120 {
                let year = Double(j) / 4
                points += [75 + year * 19.2, 287 - 220 * balance(max(0, year - delay)) / 1e6]
            }
            fill(points + [651, 287, 75, 287], c.opacity(0.09))
            line(points, c, 3)
            let total = Int(balance(30 - delay).rounded()).formatted()
            label((delay == 0 ? "Start now  $" : "Wait 10 years  $") + total, delay == 0 ? 186 : 498, 25, 19, c)
        }
        for i in 0...6 { label("\(i*5) yr", 75 + Double(i) * 96, 315, 14) }
        label("6% nominal · monthly compounding · no fees or taxes", 360, 344, 14, .gray)
    }
    func studio(_ v: Double) {
        let oak = Look.Artwork.oak
        box(104, 20, 512, 310, Look.Artwork.paper)
        for i in 0..<30 { let y = 25 + Double(i) * 10; line([108, y, 608, y], oak.opacity(0.18), 1) }
        line([314, 326, 108, 326, 108, 24, 612, 24, 612, 326, 392, 326], .white, 9)
        line([150, 24, 459, 24], Look.Artwork.water, 6)
        line([315, 326, 315, 250], oak)
        var door = Path()
        door.addArc(
            center: CGPoint(x: 315, y: 326), radius: 76, startAngle: .degrees(-90), endAngle: .zero, clockwise: false)
        g.stroke(door, with: .color(oak))
        box(475, 43, 120, 186, oak)
        box(480, 48, 110, 176, .white)
        box(480, 95, 110, 129, Look.Artwork.water.opacity(0.55))
        for i in [485.0, 537] { box(i, 53, 48, 30, .gray.opacity(0.25), 7) }
        box(145, 156, 164, 141, oak.opacity(0.58))
        box(128, 152, 58, 150, .white, 12)
        for i in 0..<3 { box(139, 161 + Double(i) * 45, 45, 43, oak.opacity(0.25), 6) }
        dot(242, 222, 32, .white)
        dot(242, 222, 27, oak)
        let x = 130 + v * 1.76
        box(x, 43, 150, 46, oak)
        for a in [x, x + 77] {
            box(a + 20, 49, 37, 17, .black.opacity(0.65)); box(a + 23, 70, 30, 9, .white);
            dot(a + 38, 102, 18, Look.Artwork.water)
        }
        label("6.4 m", 362, 10, 13)
        label("3.8 m", 657, 175, 14)
        label("Entry", 353, 346, 14)
        label("↑ N", 51, 55, 18, mint)
    }
}
