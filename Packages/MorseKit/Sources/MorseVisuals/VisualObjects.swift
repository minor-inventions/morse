import CoreGraphics
import Foundation

extension Scene.Mark {
    /// Use the same geometry for rendering, hit testing and highlighting.
    public func outline(at value: Double) -> CGPath {
        let path = CGMutablePath()
        switch shape {
        case .rect, .oval:
            let rect = CGRect(x: p[0], y: p[1], width: p[2], height: p[3])
            if shape == .rect { path.addRect(rect) } else { path.addEllipse(in: rect) }
        case .polygon, .stroke:
            path.move(to: CGPoint(x: p[0], y: p[1]))
            for i in stride(from: 2, to: p.count, by: 2) { path.addLine(to: CGPoint(x: p[i], y: p[i + 1])) }
            if shape == .polygon { path.closeSubpath() }
        case .text:
            let w = Double(text?.count ?? 0) * p[2] * 0.56
            path.addRect(CGRect(x: p[0] - w / 2, y: p[1] - p[2] / 2, width: w, height: p[2]))
        }
        var transform = CGAffineTransform(translationX: (dx ?? 0) * value / 100, y: (dy ?? 0) * value / 100)
        return path.copy(using: &transform) ?? path
    }
}

extension Scene {
    public var withoutHighlight: Scene {
        var copy = self
        copy.highlight = nil
        return copy
    }

    public var objectNames: [String] {
        var seen = Set<String>()
        return (marks ?? []).compactMap { m in
            guard let part = m.part, seen.insert(part.lowercased()).inserted else { return nil }
            return part
        }
    }

    public func object(at point: CGPoint, value: Double, hidden: Set<Int> = []) -> Int? {
        guard kind == .art, let marks, CGRect(x: 0, y: 0, width: 720, height: 360).contains(point) else { return nil }
        for mark in marks.reversed() {
            let path = mark.outline(at: value)
            let area =
                mark.shape == .stroke
                ? path.copy(
                    strokingWithWidth: max(8, mark.width ?? 2), lineCap: .round, lineJoin: .round, miterLimit: 1) : path
            guard area.contains(point) else { continue }
            guard let part = mark.part else { return nil }
            let index = objectNames.firstIndex { $0.lowercased() == part.lowercased() }
            if let index, hidden.contains(index) { continue }
            return index
        }
        return nil
    }

    public var objectNotes: [String] {
        guard kind == .art, let marks else { return [] }
        return objectNames.map { name in
            let group = marks.filter { $0.part?.lowercased() == name.lowercased() }
            let box = group.reduce(CGRect.null) { $0.union($1.outline(at: initial).boundingBoxOfPath) }
            let horizontal = box.midX < 300 ? "left" : box.midX > 420 ? "right" : "center"
            let vertical = box.midY < 140 ? "top" : box.midY > 220 ? "bottom" : "middle"
            return "\(name): \(horizontal), \(vertical) at initial position, \(group.first?.color ?? "")"
        }
    }

    func spatialMatches(_ query: String) -> [Int]? {
        let words = query.split(separator: " ").map(String.init)
        let left = words.contains("left") || words.contains("leftmost")
        let right = words.contains("right") || words.contains("rightmost")
        guard left != right else { return nil }
        let terms = words.filter { !["the", "on", "left", "leftmost", "right", "rightmost", "side"].contains($0) }
        if (kind == .bars || kind == .line), terms.count == 1, ["bar", "point", "value"].contains(terms[0]),
            !targets.isEmpty
        {
            return [left ? 0 : targets.count - 1]
        }
        if kind == .gears, let values, terms.contains("gear") {
            let position = left ? 0 : values.count - 1
            if terms == ["gear"] { return [position] }
            let matches = matching(terms.joined(separator: " "))
            return matches.contains(position) ? [position] : []
        }
        guard kind == .art, let marks, !terms.isEmpty else { return nil }
        let names = objectNames
        var positions = [(Int, CGFloat)]()
        for (i, name) in names.enumerated() {
            let tokens = name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            guard terms.allSatisfy(tokens.contains) else { continue }
            let group = marks.filter { $0.part?.lowercased() == name.lowercased() }
            guard group.allSatisfy({ ($0.dx ?? 0) == 0 }) else { return [] }
            let box = group.reduce(CGRect.null) { $0.union($1.outline(at: 0).boundingBoxOfPath) }
            positions.append((i, box.midX))
        }
        guard let x = left ? positions.map(\.1).min() : positions.map(\.1).max() else { return [] }
        if positions.count == 1 && (left ? x >= 360 : x <= 360) { return [] }
        return positions.filter { abs($0.1 - x) < 1 }.map(\.0)
    }
}
