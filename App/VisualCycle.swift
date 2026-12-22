import MorseVisuals
import SwiftUI

extension Flow {
    /// Only a single closed chain qualifies. Preserve branches in the graph layout.
    var ring: [Node]? {
        guard (3...7).contains(nodes.count), nodes.count == edges.count,
            nodes.allSatisfy({ $0.state != .offline && $0.label.count <= 20 }),
            let first = nodes.first
        else { return nil }
        var ordered = [Node]()
        var current = first
        while !ordered.contains(current) {
            ordered.append(current)
            guard let edge = edges.first(where: { $0.from == current.id }),
                let next = nodes.first(where: { $0.id == edge.to })
            else { return nil }
            current = next
        }
        return current == first && ordered.count == nodes.count ? ordered : nil
    }
}

struct CycleSurface: View {
    let nodes: [Flow.Node]
    var guideID: String?
    var body: some View {
        Canvas { context, _ in
            let pen = ScenePen(g: context)
            let step = 2 * Double.pi / Double(nodes.count)
            func point(_ angle: Double) -> [Double] { [360 + 212 * cos(angle), 180 + 125 * sin(angle)] }
            for (i, node) in nodes.enumerated() {
                let a = Double(i) * step - Double.pi / 2
                let b = a + step
                let p = point(a)
                let arc = (0...40).flatMap { point(a + step * Double($0) / 40) }
                pen.line(arc, Look.Artwork.sea.opacity(0.65), 2)
                let mid = point((a + b) / 2)
                var arrow = pen
                arrow.g.translateBy(x: mid[0], y: mid[1])
                arrow.g.rotate(by: .radians(atan2(125 * cos((a + b) / 2), -212 * sin((a + b) / 2))))
                arrow.fill([-8, -7, 9, 0, -8, 7], Look.Artwork.sea)
                if node.id == guideID {
                    pen.dot(p[0], p[1], 17, Look.Artwork.sea.opacity(0.35))
                }
                pen.dot(p[0], p[1], 7, node.state == .emphasized ? Look.Artwork.gold : Look.Artwork.sea)
                let side = abs(sin(a)) < 0.42
                let offset = side ? 0.0 : (sin(a) < 0 ? -26.0 : 26.0)
                let x = side ? p[0] + (cos(a) < 0 ? -72 : 72) : p[0]
                pen.label(
                    node.label, x, p[1] + offset, min(19, 220 / Double(max(node.label.count, 1))),
                    node.id == guideID ? Look.Artwork.sea : .white)
            }
        }.frame(width: 720, height: 360)
    }
}
