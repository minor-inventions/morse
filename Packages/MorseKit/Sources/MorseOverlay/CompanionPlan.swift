import CoreGraphics

/// Where the companion cursor goes for one step: a dark point at the spot, with Morse's face
/// riding beside it, below and to the right unless that side has no room. Drawn beside the
/// user's own pointer, never moving or replacing it. Local display points, y up.
public struct CompanionPlan: Equatable, Sendable {
    /// What the eyes say.
    public enum Gaze: Equatable, Sendable {
        /// Looking along the way it's going.
        case lead(CGVector)
        /// At the words, while it types.
        case down
        /// Waiting for the screen, or for the user to let a step go ahead.
        case up
        case ahead
    }

    /// The point's tip: the exact spot, or just inside a named control's edge.
    public var tip: CGPoint
    /// Which side the face rides on: (1, -1) is below-right, the default.
    public var side: CGVector

    /// The face's centre from the tip, below-right: the mockup Savi picked.
    static let reach = CGVector(dx: 25.5, dy: 24)
    /// The face, its point and a little room, as a box from the tip, below-right.
    static let body = CGRect(x: -2, y: -36, width: 43, height: 38)
    /// Where the face may go, best first: below-right, below-left, above-right, above-left.
    static let sides = [
        CGVector(dx: 1, dy: -1), CGVector(dx: -1, dy: -1), CGVector(dx: 1, dy: 1), CGVector(dx: -1, dy: 1),
    ]
    /// How far inside a named control's edge the tip stops: it points at the control, the
    /// face hangs off it and its label stays clear.
    static let inset: CGFloat = 3

    public var face: CGPoint { CGPoint(x: tip.x + side.dx * Self.reach.dx, y: tip.y + side.dy * Self.reach.dy) }

    /// The room the cursor takes on screen.
    public var frame: CGRect { Self.frame(tip: tip, side: side) }

    static func frame(tip: CGPoint, side: CGVector) -> CGRect {
        let box = body
        let x = side.dx > 0 ? box.minX : -box.maxX
        let y = side.dy < 0 ? box.minY : -box.maxY
        return CGRect(x: tip.x + x, y: tip.y + y, width: box.width, height: box.height)
    }

    /// The tip at `point`, or on `control`'s edge facing the face, and the first side whose
    /// face stays inside `bounds` and off `avoid` (things beside the target). With no clear
    /// side, the one that covers least.
    public static func at(_ point: CGPoint, control: CGRect? = nil, in bounds: CGRect, avoiding avoid: [CGRect] = [])
        -> Self
    {
        var best: (plan: Self, cover: CGFloat)?
        for side in sides {
            let tip = control.map { Self.edge(of: $0, side: side) } ?? point
            let room = frame(tip: tip, side: side)
            var cover = avoid.reduce(CGFloat.zero) { $0 + ArrowGeometry.area(room.intersection($1)) }
            if let control { cover += ArrowGeometry.area(room.insetBy(dx: 2, dy: 2).intersection(control)) }
            if !bounds.contains(room) {
                cover += 1_000_000 + ArrowGeometry.area(room) - ArrowGeometry.area(room.intersection(bounds))
            }
            let plan = Self(tip: tip, side: side)
            if cover == 0 { return plan }
            if best == nil || cover < best!.cover { best = (plan, cover) }
        }
        return best!.plan
    }

    /// Just inside the edge the face hangs from, a third of the way along from the side the
    /// face doesn't ride on: the face then sits clear of the control's label. A small control
    /// is pointed at in its middle.
    static func edge(of control: CGRect, side: CGVector) -> CGPoint {
        let x =
            control.width < 24
            ? control.midX : side.dx > 0 ? control.minX + control.width * 0.32 : control.maxX - control.width * 0.32
        let inset = min(Self.inset, control.height / 2)
        let y = side.dy < 0 ? control.minY + inset : control.maxY - inset
        return CGPoint(x: x, y: y)
    }

    /// Typing: the tip parks just after the caret, at its foot, so the face hangs below the
    /// line being written and off the words already there.
    public static func parked(beside caret: CGRect, in bounds: CGRect, avoiding avoid: [CGRect] = []) -> Self {
        at(CGPoint(x: caret.maxX + 3, y: caret.minY), in: bounds, avoiding: avoid)
    }

    /// How long the cursor takes to get from `from` to `to`: quick for a hop, never 300 ms.
    /// It travels alongside the step, which never waits for it.
    public static func travel(from: CGPoint, to: CGPoint) -> Double {
        let distance = hypot(to.x - from.x, to.y - from.y)
        guard distance >= 1 else { return 0 }
        return min(CompanionMotion.longestTravel, 0.12 + distance / 2400)
    }

    /// Where the eyes sit inside the face for `gaze`: points from their resting place.
    public static func eyes(_ gaze: Gaze) -> CGVector {
        switch gaze {
        case .ahead: return .zero
        case .down: return CGVector(dx: 0, dy: -1.6)
        case .up: return CGVector(dx: 0, dy: 1.8)
        case .lead(let way):
            let length = hypot(way.dx, way.dy)
            return length < 1 ? .zero : CGVector(dx: 1.4 * way.dx / length, dy: 1.4 * way.dy / length)
        }
    }
}

/// The companion's timings, checked by `CompanionMotionTests` against the pill's motion rules:
/// nothing over 300 ms, exits quicker than entrances, no pulsing.
public enum CompanionMotion {
    /// The cursor never takes longer than this to reach a step.
    public static let longestTravel = 0.28
    /// The eyes turn.
    public static let look = 0.2
    /// One nod on a click: down to `nodScale` and back.
    public static let nod = 0.16
    public static let nodScale: CGFloat = 0.86
    /// The warm ring from the click's exact point.
    public static let ripple = 0.3
    /// One blink when the run is done, then the fade.
    public static let blink = 0.12
    /// With no new step this long after the last one settled, Morse is waiting for the screen
    /// or the planner: the eyes look up.
    public static let idle: Duration = .milliseconds(700)
}
