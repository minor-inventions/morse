import CoreGraphics

/// Choose from the space around a mark. No extra planner turn or cursor movement.
struct CursorPlan: Equatable {
    enum Tool: Equatable { case hand, laser, magnet, lens, compact }

    enum Intent {
        case point, precise, indicate, tap, carry, read(CGSize)

        var tools: [Tool] {
            switch self {
            case .point: [.hand, .laser]
            case .precise, .indicate: [.laser, .hand]
            case .tap: [.hand]
            case .carry: [.magnet]
            case .read: [.lens]
            }
        }
    }

    let tool: Tool
    let tip: CGPoint
    let hand: CGPoint
    let face: CGPoint
    let out: CGVector

    /// The dot itself points when there is no clear approach for a separate
    /// hand or laser. Keep the tip just off the target, even in a keypad.
    static let compactReach: CGFloat = 8.75

    static func compact(for target: CGRect, in bounds: CGRect, avoiding avoid: [CGRect]) -> Self {
        let arrow = ArrowGeometry.plan(
            to: target, length: compactReach + 1.5 - ArrowGeometry.gap, avoid: avoid, bounds: bounds)
        let tip = CGPoint(x: arrow.tail.x - compactReach * arrow.out.dx, y: arrow.tail.y - compactReach * arrow.out.dy)
        return Self(tool: .compact, tip: tip, hand: arrow.tail, face: arrow.tail, out: arrow.out)
    }

    /// Leave the target visible, with room for the face, tool and entrance.
    static func choose(
        for target: CGRect, in bounds: CGRect, avoiding avoid: [CGRect],
        intent: Intent, preferred: CGVector? = nil
    ) -> Self? {
        let size: CGSize
        if case .read(let measured) = intent { size = measured } else { size = CGSize(width: 16, height: 16) }
        var directions = ArrowGeometry.directions.sorted {
            ArrowGeometry.facing($0, target: target, bounds: bounds)
                < ArrowGeometry.facing($1, target: target, bounds: bounds)
        }
        if let preferred, let index = directions.firstIndex(of: preferred) {
            directions.insert(directions.remove(at: index), at: 0)
        }
        for tool in intent.tools {
            let reach: CGFloat = tool == .laser ? 56 : size.width / 2
            for vector in directions {
                // Keep the face upright and the magnified label horizontal.
                if tool == .lens && vector.dx != 0 { continue }
                var plan = ArrowGeometry.make(vector, to: target, length: reach, capsule: nil)
                if tool == .laser {
                    // Keep the barrel back, but check the entire beam up to its spot.
                    var obstacles = avoid
                    if case .indicate = intent {
                        plan.tip = CGPoint(x: target.midX, y: target.midY)
                        // A short, wide control can contain the named pixel without
                        // containing the whole 32 pt placement box.
                        obstacles.removeAll { $0.contains(plan.tip) }
                    } else {
                        let inset = ArrowGeometry.gap + min(2, min(target.width, target.height) / 2)
                        plan.tip.x -= vector.dx * inset
                        plan.tip.y -= vector.dy * inset
                    }
                    guard ArrowGeometry.covered(plan, avoid: obstacles) == 0 else { continue }
                }
                let hand =
                    tool == .lens
                    ? CGPoint(x: target.midX, y: plan.tip.y + vector.dy * size.height / 2) : plan.tail
                let face = CGPoint(
                    x: hand.x + vector.dx * (size.width / 2 + 17),
                    y: hand.y + vector.dy * (size.height / 2 + 14))
                let head = CGRect(x: face.x - 16, y: face.y - 13, width: 32, height: 26)
                let grip = CGRect(
                    x: hand.x - size.width / 2, y: hand.y - size.height / 2, width: size.width, height: size.height)
                let area = head.union(grip)
                let room = area.union(area.offsetBy(dx: 5 * vector.dx, dy: 5 * vector.dy)).insetBy(dx: -2, dy: -2)
                guard bounds.insetBy(dx: 2, dy: 2).contains(room), !room.intersects(target),
                    !avoid.contains(where: { room.intersects($0) })
                else { continue }
                return Self(tool: tool, tip: plan.tip, hand: hand, face: face, out: vector)
            }
        }
        return nil
    }
}
