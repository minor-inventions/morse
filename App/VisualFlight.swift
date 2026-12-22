import MorseVisuals
import SwiftUI

extension ScenePen {
    /// Schematic at fixed airspeed, below stall. Arrow length illustrates a trend only.
    func flight(_ angle: Double, _ time: Double, _ guide: Int?) {
        let blue = Look.Artwork.airflow
        let shade = Look.Artwork.shade
        let rad = angle * Double.pi / 180
        func anchor(_ x: Double, _ y: Double) -> [Double] {
            [360 + (x - 360) * cos(rad) + (y - 180) * sin(rad), 180 - (x - 360) * sin(rad) + (y - 180) * cos(rad)]
        }
        for i in -2...2 {
            var coords = [Double]()
            for j in 0...72 {
                let x = Double(j) * 10
                let bend = exp(-pow((x - 370) / 124, 2))
                let y = 180 + Double(i) * 37 + (i < 0 ? -33 : 26) * bend + max(0, 350 - x) * angle / 112
                coords += [x, y]
            }
            line(coords, blue.opacity(0.26), 1.3)
            for j in 0...3 {
                let phase = (time * 0.25 + Double(j) / 4 + Double(i + 2) * 0.04).truncatingRemainder(dividingBy: 1)
                let k = 2 * Int((1 - phase) * 71)
                dot(coords[k], coords[k + 1], 2, blue)
            }
        }
        var plane = self
        plane.g.translateBy(x: 360, y: 180)
        plane.g.rotate(by: .degrees(-angle))
        plane.g.translateBy(x: -360, y: -180)
        plane.fill([166, 174, 126, 98, 150, 98, 227, 169], blue)
        plane.fill([126, 98, 136, 98, 177, 171, 166, 171], mint)
        plane.fill([356, 168, 274, 105, 306, 105, 429, 169], shade)
        var body = Path()
        body.move(to: CGPoint(x: 124, y: 165))
        body.addLine(to: CGPoint(x: 502, y: 156))
        body.addCurve(to: CGPoint(x: 581, y: 181), control1: CGPoint(x: 547, y: 155), control2: CGPoint(x: 536, y: 169))
        body.addQuadCurve(to: CGPoint(x: 515, y: 200), control: CGPoint(x: 609, y: 201))
        body.addLine(to: CGPoint(x: 258, y: 200))
        body.closeSubpath()
        plane.g.fill(body, with: .color(Look.Artwork.wing))
        plane.fill([526, 161, 544, 165, 557, 174, 523, 174], shade)
        for i in 0..<20 { plane.dot(243 + Double(i) * 13, 176, 3.4, shade) }
        plane.fill([231, 181, 139, 147, 110, 147, 178, 181], mint)
        plane.fill([435, 185, 303, 249, 256, 249, 351, 185], blue)
        plane.fill([256, 249, 289, 249, 329, 215, 305, 215], mint)
        plane.g.fill(
            Path(roundedRect: CGRect(x: 383, y: 207, width: 71, height: 25), cornerRadius: Look.Radius.md),
            with: .color(gold))
        plane.line([442, 211, 442, 228], shade, 5)
        let lift = 108 - 3 * angle
        if let guide {
            let points = [
                [584.0, 48], [361, lift - 29], [635, anchor(635, 151)[1]], anchor(301, 229),
                anchor(417, 218), anchor(150, 122), anchor(154, 158), [238, 319],
            ]
            if points.indices.contains(guide) {
                let p = points[guide]
                g.stroke(
                    Path(ellipseIn: CGRect(x: p[0] - 57, y: p[1] - 24, width: 114, height: 48)), with: .color(mint),
                    lineWidth: 4)
            }
        }
        line([361, 143, 361, lift], mint, 4)
        fill([351, lift + 3, 371, lift + 3, 361, lift - 12], mint)
        label("Lift", 361, lift - 29, 19, mint, bold: true)
        plane.line([590, 175, 673, 175], gold, 4)
        plane.fill([672, 166, 689, 175, 672, 184], gold)
        label("Thrust", 635, anchor(635, 151)[1], 18, gold, bold: true)
        line(anchor(150, 122) + [107, 65, 51, 65], mint)
        label("Tail · rudder", 92, 45, 17)
        line(anchor(154, 158) + [100, 269, 44, 269], mint)
        label("Elevator", 79, 289, 16)
        line(anchor(300, 232) + [251, 299], mint)
        label("Wing · aileron", 238, 319, 17)
        line(anchor(414, 222) + [465, 288], gold)
        label("Engine", 475, 306, 17)
        label("← Airflow", 584, 48, 17, blue)
        label("α  \(angle.formatted())°", 642, 312, 21, mint, bold: true)
    }
}
