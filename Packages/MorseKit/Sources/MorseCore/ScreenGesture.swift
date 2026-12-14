import Foundation

/// A short trail in global Accessibility points, owned by one Ask. Only its focus leaves the recorder.
public struct ScreenGesture: Sendable {
    public enum Focus: Sendable, Equatable {
        case point(CGPoint)
        case circle(CGRect)
    }

    public private(set) var points: [CGPoint] = []
    public private(set) var focus: Focus?

    public init() {}

    public mutating func add(_ point: CGPoint) {
        guard point.x.isFinite, point.y.isFinite else { return }
        if let last = points.last, hypot(last.x - point.x, last.y - point.y) < 3 { return }
        points.append(point)
        if points.count > 120 { points.removeFirst() }
        if let loop = closedLoop(ending: point) {
            focus = .circle(loop)
        } else if case .circle(let loop) = focus, loop.insetBy(dx: -14, dy: -14).contains(point) {
            // Keep the loop if the hand drifts a little as the user releases the key.
        } else {
            focus = .point(point)
        }
    }

    /// Walk backwards so moving *to* the thing before circling it doesn't enlarge the box.
    /// The signed area rejects backtracking and narrow squiggles even if their ends meet.
    private func closedLoop(ending end: CGPoint) -> CGRect? {
        var bounds = CGRect(origin: end, size: .zero)
        var twiceArea: CGFloat = 0
        var last = end
        for (i, p) in points.reversed().enumerated() {
            bounds = bounds.union(CGRect(origin: p, size: .zero))
            twiceArea += (p.x - end.x) * (last.y - end.y) - (p.y - end.y) * (last.x - end.x)
            last = p
            let short = min(bounds.width, bounds.height)
            guard i >= 7, short >= 18, hypot(p.x - end.x, p.y - end.y) <= max(9, short * 0.28),
                abs(twiceArea) > bounds.width * bounds.height
            else { continue }
            return bounds
        }
        return nil
    }
}
