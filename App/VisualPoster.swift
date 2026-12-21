import SwiftUI

extension ScenePen {
    func poster(_ scene: VisualScene, _ choice: Int) {
        let colors = Look.Artwork.posters[choice - 1].map(Look.Artwork.rgb)
        let fg = colors[1], ink = colors[2]
        box(0, 0, 720, 360, colors[0], 0)
        for i in 0..<27 {
            let r = 32 + Double(i) * 6
            g.stroke(
                Path(ellipseIn: CGRect(x: 545 - r, y: 188 - r, width: 2 * r, height: 2 * r)),
                with: .color(ink.opacity(0.27)), lineWidth: 1)
        }
        dot(543, 187, 32, fg)
        label("Nº 09     /     J A Z Z     S E R I E S", 160, 36, 14, ink)
        for (i, word) in (scene.labels ?? ["After", "Hours"]).prefix(2).enumerated() {
            var pen = g
            let type = pen.resolve(Text(verbatim: word).font(.custom("Georgia-Italic", size: 112)).foregroundColor(ink))
            let w = type.measure(in: CGSize(width: 10000, height: 160)).width
            pen.translateBy(x: 25, y: 112 + Double(i) * 105)
            pen.scaleBy(x: min(1, 345 / max(1, w)), y: 1)
            pen.draw(type, at: .zero, anchor: .leading)
        }
        line([40, 290, 343, 290], fg, 4)
        label("M I D N I G H T    •    J A Z Z   C L U B", 190, 324, 15, ink)
        var horn = Path()
        horn.move(to: CGPoint(x: 420, y: 36))
        horn.addQuadCurve(to: CGPoint(x: 516, y: 98), control: CGPoint(x: 525, y: 13))
        horn.addLine(to: CGPoint(x: 493, y: 244))
        horn.addCurve(to: CGPoint(x: 590, y: 229), control1: CGPoint(x: 481, y: 306), control2: CGPoint(x: 577, y: 310))
        horn.addLine(to: CGPoint(x: 578, y: 140))
        horn.addLine(to: CGPoint(x: 679, y: 115))
        horn.addQuadCurve(to: CGPoint(x: 640, y: 232), control: CGPoint(x: 646, y: 167))
        horn.addCurve(to: CGPoint(x: 446, y: 237), control1: CGPoint(x: 623, y: 373), control2: CGPoint(x: 422, y: 376))
        horn.addLine(to: CGPoint(x: 485, y: 89))
        horn.addQuadCurve(to: CGPoint(x: 421, y: 59), control: CGPoint(x: 488, y: 56))
        g.fill(horn, with: .color(fg))
        fill([421, 36, 377, 55, 419, 59], ink)
        for i in 0..<6 { dot(495 - Double(i) * 5.5, 110 + Double(i) * 24, 7, ink) }
        var bell = g
        bell.translateBy(x: 627, y: 126)
        bell.rotate(by: .degrees(-14))
        bell.fill(Path(ellipseIn: CGRect(x: -55, y: -12, width: 110, height: 24)), with: .color(ink))
    }
}
