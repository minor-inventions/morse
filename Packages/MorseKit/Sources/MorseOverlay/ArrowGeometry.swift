import CoreGraphics

/// Where a pointer, an arrow and its words, or a label go round a target
/// (docs/adr/0032-the-talker-talks-the-locator-locates-marks-name.md): from clear space, at the
/// middle of an edge or a corner, never over the target and, where there's any choice,
/// never over the things beside it, like its own label. Pure, so every rule is a test.
/// Works in any one coordinate space; the overlay uses each display's own.
public enum ArrowGeometry {
    /// One way in: where the tip touches and the way back out to the tail.
    public struct Plan: Sendable, Equatable {
        public var tip: CGPoint
        public var tail: CGPoint
        /// Unit vector from tip to tail.
        public var out: CGVector
        /// Where the words' capsule goes, for an arrow with words.
        public var capsule: CGRect?
    }

    /// The gap between the target and the tip.
    public static let gap: CGFloat = 6
    /// How far apart the shaft's sides are when checking what it covers.
    static let shaftWidth: CGFloat = 10

    /// The eight ways in, axis first: straight lines read as ruled, like the mark.
    static let directions: [CGVector] = {
        let d = 1 / CGFloat(2).squareRoot()
        return [
            CGVector(dx: -1, dy: 0), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1), CGVector(dx: 0, dy: -1),
            CGVector(dx: -d, dy: d), CGVector(dx: d, dy: d), CGVector(dx: -d, dy: -d), CGVector(dx: d, dy: -d),
        ]
    }()

    /// The best way in to `target` for a shaft `length` long with an optional capsule of
    /// `capsule` size at its tail. `avoid`: things it shouldn't cover. `bounds`: where it
    /// must stay.
    public static func plan(
        to target: CGRect, length: CGFloat, capsule: CGSize? = nil, avoid: [CGRect], bounds: CGRect
    ) -> Plan {
        var best: (plan: Plan, cost: CGFloat)?
        for (index, out) in directions.enumerated() {
            let plan = make(out, to: target, length: length, capsule: capsule)
            var cost = covered(plan, avoid: avoid)
            // Off the display: only if there's nothing else.
            let parts = [segmentBox(plan)] + (plan.capsule.map { [$0] } ?? [])
            for part in parts where !bounds.insetBy(dx: 8, dy: 8).contains(part) { cost += 1_000_000 }
            // Never over the target itself (a capsule pushed back across it).
            if let capsule = plan.capsule, capsule.intersects(target.insetBy(dx: -gap, dy: -gap)) { cost += 500_000 }
            // Among equals: straight before diagonal, and from the side facing the middle.
            cost += CGFloat(index >= 4 ? 40 : 0) + facing(out, target: target, bounds: bounds)
            if best == nil || cost < best!.cost { best = (plan, cost) }
        }
        return best!.plan
    }

    /// Where a label's capsule goes beside `target`: right, left, below or above, whichever
    /// covers least.
    public static func label(_ size: CGSize, beside target: CGRect, avoid: [CGRect], bounds: CGRect) -> CGRect {
        let spacing: CGFloat = 10
        let options = [
            CGRect(x: target.maxX + spacing, y: target.midY - size.height / 2, width: size.width, height: size.height),
            CGRect(
                x: target.minX - spacing - size.width, y: target.midY - size.height / 2, width: size.width,
                height: size.height),
            CGRect(x: target.minX, y: target.minY - spacing - size.height, width: size.width, height: size.height),
            CGRect(x: target.minX, y: target.maxY + spacing, width: size.width, height: size.height),
        ]
        var best: (rect: CGRect, cost: CGFloat)?
        for (index, rect) in options.enumerated() {
            var cost = avoid.reduce(0) { $0 + area($1.intersection(rect)) } + CGFloat(index) * 10
            if !bounds.insetBy(dx: 8, dy: 8).contains(rect) { cost += 1_000_000 }
            if best == nil || cost < best!.cost { best = (rect, cost) }
        }
        return best!.rect
    }

    static func make(_ out: CGVector, to target: CGRect, length: CGFloat, capsule: CGSize?) -> Plan {
        // The middle of an edge for straight ways in, the corner for diagonal ones.
        let edge = CGPoint(
            x: out.dx == 0 ? target.midX : (out.dx > 0 ? target.maxX : target.minX),
            y: out.dy == 0 ? target.midY : (out.dy > 0 ? target.maxY : target.minY))
        let tip = CGPoint(x: edge.x + out.dx * gap, y: edge.y + out.dy * gap)
        let tail = CGPoint(x: tip.x + out.dx * length, y: tip.y + out.dy * length)
        var box: CGRect?
        if let capsule {
            // The capsule's nearest edge on the tail.
            let center = CGPoint(
                x: tail.x + out.dx * (capsule.width / 2 + 4), y: tail.y + out.dy * (capsule.height / 2 + 4))
            box = CGRect(
                x: center.x - capsule.width / 2, y: center.y - capsule.height / 2, width: capsule.width,
                height: capsule.height)
        }
        return Plan(tip: tip, tail: tail, out: out, capsule: box)
    }

    /// How much of `avoid` the shaft and capsule cover, in square points.
    static func covered(_ plan: Plan, avoid: [CGRect]) -> CGFloat {
        var total: CGFloat = 0
        // The shaft as a few small boxes along it, so a diagonal isn't one big rect.
        let steps = 8
        for step in 0..<steps {
            let t0 = CGFloat(step) / CGFloat(steps)
            let t1 = CGFloat(step + 1) / CGFloat(steps)
            let a = CGPoint(
                x: plan.tip.x + (plan.tail.x - plan.tip.x) * t0, y: plan.tip.y + (plan.tail.y - plan.tip.y) * t0)
            let b = CGPoint(
                x: plan.tip.x + (plan.tail.x - plan.tip.x) * t1, y: plan.tip.y + (plan.tail.y - plan.tip.y) * t1)
            let piece = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
                .insetBy(dx: -shaftWidth / 2, dy: -shaftWidth / 2)
            total += avoid.reduce(0) { $0 + area($1.intersection(piece)) }
        }
        if let capsule = plan.capsule { total += avoid.reduce(0) { $0 + area($1.intersection(capsule)) } * 2 }
        return total
    }

    static func segmentBox(_ plan: Plan) -> CGRect {
        CGRect(
            x: min(plan.tip.x, plan.tail.x), y: min(plan.tip.y, plan.tail.y), width: abs(plan.tip.x - plan.tail.x),
            height: abs(plan.tip.y - plan.tail.y))
    }

    /// A small cost for coming from the side away from the middle of the display: marks
    /// come in from where there's usually room.
    static func facing(_ out: CGVector, target: CGRect, bounds: CGRect) -> CGFloat {
        let toMiddle = CGVector(dx: bounds.midX - target.midX, dy: bounds.midY - target.midY)
        let length = max((toMiddle.dx * toMiddle.dx + toMiddle.dy * toMiddle.dy).squareRoot(), 1)
        let along = (out.dx * toMiddle.dx + out.dy * toMiddle.dy) / length
        return (1 - along) * 15
    }

    static func area(_ rect: CGRect) -> CGFloat {
        rect.isNull || rect.isEmpty ? 0 : rect.width * rect.height
    }
}
