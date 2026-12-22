import MorseVisuals
import SwiftUI

extension ScenePen {
    func mechanics(_ scene: VisualScene, _ percent: Double, _ time: Double) {
        let phase = (time / 4 + percent / 100).truncatingRemainder(dividingBy: 1)
        let angle = 2 * Double.pi * phase
        func ball(_ x: Double, _ y: Double, _ r: Double) {
            let shape = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
            g.fill(
                shape,
                with: .radialGradient(
                    Gradient(colors: [.white, mint, Look.Artwork.water]), center: CGPoint(x: x - r / 3, y: y - r / 3),
                    startRadius: 0, endRadius: r * 1.4))
        }
        switch scene.kind {
        case .orbit:
            let orbit = CGRect(x: 125, y: 35, width: 470, height: 282)
            g.stroke(Path(ellipseIn: orbit), with: .color(sky.opacity(0.6)), lineWidth: 2)
            dot(360, 176, 41, gold.opacity(0.15))
            dot(360, 176, 31, gold)
            let x = 360 + 235 * cos(angle), y = 176 + 141 * sin(angle)
            line([360, 176, x, y], gold.opacity(0.4))
            ball(x, y, 18)
            label("Circular orbit · tilted view", 360, 340, 16)
        case .pendulum:
            let length = 96 + 1.52 * percent
            let a = 0.65 * cos(time * Double.pi / 2 * sqrt(248 / length))
            line([288, 32, 432, 32], sky, 6)
            let x = 360 + length * sin(a), y = 32 + length * cos(a)
            var arc = Path()
            arc.addArc(
                center: CGPoint(x: 360, y: 32), radius: length, startAngle: .radians(.pi / 2 - 0.65),
                endAngle: .radians(.pi / 2 + 0.65), clockwise: false)
            g.stroke(arc, with: .color(mint.opacity(0.4)), lineWidth: 3)
            line([360, 32, x, y], scene.highlight == 2 ? gold : .white, 3)
            dot(360, 32, 7, gold)
            ball(x, y, 23)
            if scene.highlight == 0 {
                g.stroke(
                    Path(ellipseIn: CGRect(x: x - 25, y: y - 25, width: 50, height: 50)), with: .color(gold),
                    lineWidth: 5)
            }
            if scene.highlight == 1 {
                g.stroke(
                    Path(ellipseIn: CGRect(x: 346, y: 18, width: 28, height: 28)), with: .color(gold), lineWidth: 4)
            }
            label("Fastest at the bottom", 360, 333, 17)
        case .spring:
            line([100, 68, 100, 260], sky, 8)
            let mass = scene.values?.first ?? 1
            let k = scene.values?.last ?? Double.pi * Double.pi / 4
            let x =
                400 + 160
                * Mechanism.spring(
                    seconds: time + percent / 100 * 2 * Double.pi * sqrt(mass / k), mass: mass, stiffness: k)
            label(
                "Mass " + mass.formatted() + " kg   ·   Stiffness "
                    + k.formatted(.number.precision(.fractionLength(0...2))) + " N/m", 360, 28, 17, mint)
            var p = [100.0, 170]
            for i in 1...26 { p += [100 + (x - 100) * Double(i) / 27, 170 + (i % 2 == 0 ? -32 : 32)] }
            line(p + [x, 170], mint, 4)
            box(x, 130, 80, 80, gold, 8)
            line([100, 215, 665, 215], sky)
            line([440, 227, 440, 250], .white)
            label("Equilibrium", 440, 270)
        case .wheel:
            let x = 110 + 500 * phase
            line([40, 270, 680, 270], sky)
            dot(x, 180, 90, mint)
            dot(x, 180, 81, .black)
            for i in 0..<8 {
                let a = Double(i) * Double.pi / 4 + (x - 110) / 90
                line([x, 180, x + 81 * sin(a), 180 - 81 * cos(a)], sky, 3)
                if i == 0 { dot(x + 81 * sin(a), 180 - 81 * cos(a), 8, gold) }
            }
            dot(x, 180, 11, .white)
            label("Rolling without slipping", 360, 315)
        default:
            let y = 80 + 195 * pow(2 * phase - 1, 2)
            line([140, 300, 580, 300], sky)
            dot(360, 80, 25, mint.opacity(0.1))
            line([360, 80, 360, y], mint.opacity(0.35))
            ball(360, y, 25)
            label("Ideal bounce · no energy lost", 360, 330, 16)
        }
    }
}
