import CoreGraphics
import Foundation

extension Scene {
    /// Centered labels on the default frame. Callers may supply platform glyph metrics.
    public func labelWarnings(
        measure: (String, Double) -> CGSize = { CGSize(width: Double($0.count) * $1 * 0.53, height: $1) }
    ) -> Set<String> {
        var boxes = [CGRect]()
        var issues = Set<String>()
        let board = CGRect(x: 0, y: 0, width: 720, height: 360)
        func check(_ text: String?, _ p: [Double], _ dx: Double, _ dy: Double) {
            guard let text, p.count == 3 else { return }
            let s = measure(text, p[2])
            let b = CGRect(x: p[0] + dx - s.width / 2, y: p[1] + dy - s.height / 2, width: s.width, height: s.height)
            if !board.contains(b) { issues.insert("clipped") }
            if boxes.contains(where: { a in
                let i = a.intersection(b)
                return !i.isNull && i.width * i.height > 0.25 * min(a.width * a.height, b.width * b.height)
            }) {
                issues.insert("overlap")
            }
            boxes.append(b)
        }
        for mark in marks ?? [] where mark.shape == .text {
            check(mark.text, mark.p, (mark.dx ?? 0) * initial / 100, (mark.dy ?? 0) * initial / 100)
        }
        for item in document?.frame(seconds: 0, values: [:]) ?? [] where item.layer.shape == .text {
            check(item.layer.label, item.layer.points, item.dx, item.dy)
        }
        return issues
    }
}
