import CoreGraphics
import Foundation

/// Each strongly connected group shares a column. Counting distinct ancestors
/// outside the group strictly increases along every edge between groups.
public struct FlowLayout: Sendable {
    public let frames: [String: CGRect]
    public let paths: [[CGPoint]]
    public let size: CGSize
    public let needsExpansion: Bool
    public let readingOrder: [String]

    public init(
        _ flow: Flow, viewport: CGSize, previous: FlowLayout? = nil,
        measure: (Flow.Node) -> CGSize
    ) throws {
        let ids = flow.nodes.map(\.id)
        var ancestors = Dictionary(uniqueKeysWithValues: ids.map { ($0, Set([$0])) })
        for edge in flow.edges { ancestors[edge.to, default: []].insert(edge.from) }
        for middle in ids {
            try Task.checkCancellation()
            let inherited = ancestors[middle, default: []]
            for id in ids where ancestors[id, default: []].contains(middle) {
                ancestors[id, default: []].formUnion(inherited)
            }
        }
        let columns = Dictionary(grouping: flow.nodes) { node in
            ancestors[node.id, default: []].filter { !(ancestors[$0]?.contains(node.id) ?? false) }.count
        }
        var boxes = [String: CGRect]()
        var order = [String]()
        var x: CGFloat = 32
        var bottom: CGFloat = 0
        for rank in columns.keys.sorted() {
            var y: CGFloat = 32
            var right = x
            let column = columns[rank, default: []].sorted {
                (previous?.frames[$0.id]?.minY ?? .infinity) < (previous?.frames[$1.id]?.minY ?? .infinity)
            }
            for node in column {
                let label = measure(node)
                guard (0...10000).contains(label.width), (0...10000).contains(label.height) else {
                    throw VisualError.invalid
                }
                let box = CGRect(x: x, y: y, width: max(80, label.width + 32), height: max(40, label.height + 20))
                boxes[node.id] = box
                order.append(node.id)
                right = max(right, box.maxX)
                y = box.maxY + 24
            }
            x = right + 64
            bottom = max(bottom, y)
        }
        // Centre each rank so a fan-out forks around its source, not below it.
        for column in columns.values {
            let end = column.compactMap { boxes[$0.id]?.maxY }.max() ?? 0
            let shift = (bottom - 24 - end) / 2
            for node in column { boxes[node.id]?.origin.y += shift }
        }
        var routes = [[CGPoint]]()
        for edge in flow.edges {
            guard let a = boxes[edge.from], let b = boxes[edge.to] else { throw VisualError.invalid }
            let start = CGPoint(x: a.maxX, y: a.midY)
            let end = CGPoint(x: b.minX, y: b.midY)
            // A column's free gutter is beyond its widest box.
            let exit = (boxes.values.filter { $0.minX == a.minX }.map(\.maxX).max() ?? a.maxX) + 16
            let entry = b.minX - 16
            var path = [start, CGPoint(x: exit, y: start.y)]
            if boxes.values.contains(where: { $0.minX > a.minX && $0.minX < b.minX }) || a.minX == b.minX {
                path += [CGPoint(x: exit, y: 12), CGPoint(x: entry, y: 12), CGPoint(x: entry, y: end.y)]
            } else {
                path.append(CGPoint(x: exit, y: end.y))
            }
            routes.append(path + [end])
        }
        frames = boxes
        paths = routes
        readingOrder = order
        size = CGSize(width: x - 32, height: bottom)
        needsExpansion = size.width > viewport.width || size.height > viewport.height
    }
}
