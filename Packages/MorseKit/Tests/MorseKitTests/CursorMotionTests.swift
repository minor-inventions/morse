import QuartzCore
import Testing

@testable import MorseOverlay

@MainActor @Suite struct CursorMotionTests {
    @Test("The dot extends one finger without changing path topology or moving the palm")
    func finger() throws {
        let rect = CGRect(x: 90, y: 60, width: 60, height: 22)
        let mark = DrawnMark(
            Placed(.point, rect), at: rect,
            in: CGRect(x: 0, y: 0, width: 320, height: 180), style: .morse, scale: 2)
        let finger = try #require(mark.companion?.tool as? CAShapeLayer)
        func contour(_ time: Double, reduced: Bool = false) throws -> CGPath {
            mark.pose(at: time, reduceMotion: reduced)
            return try #require(finger.path)
        }
        func elements(_ path: CGPath) -> [CGPathElementType] {
            var types = [CGPathElementType]()
            path.applyWithBlock { types.append($0.pointee.type) }
            return types
        }
        let dot = try contour(0.09)
        let opening = try contour(0.13)
        let final = try contour(1)
        #expect(elements(dot) == elements(final))
        #expect(abs(dot.boundingBoxOfPath.width - 8) < 0.02)
        #expect(dot.boundingBoxOfPath.width < opening.boundingBoxOfPath.width)
        #expect(opening.boundingBoxOfPath.width < final.boundingBoxOfPath.width)
        #expect(abs(dot.boundingBoxOfPath.maxX - final.boundingBoxOfPath.maxX) < 1e-9)
        // At the base of the rounded cap the finger is just over half as
        // thick as the palm. The tip stays within its original footprint.
        #expect(final.contains(CGPoint(x: -5.44, y: -0.75)))
        #expect(final.contains(CGPoint(x: -5.44, y: 3.3)))
        #expect(final.contains(CGPoint(x: -7.5, y: 1.28)))
        #expect(!final.contains(CGPoint(x: -7.5, y: 2.5)))
        #expect(try contour(0, reduced: true).boundingBoxOfPath == final.boundingBoxOfPath)
    }

    @Test("A handoff starts at the old face, then the tool arrives. A distant target starts fresh.")
    func handoff() throws {
        let target = CGRect(x: 360, y: 160, width: 70, height: 22)
        func arrive(_ origin: CGPoint, reduced: Bool = false) throws -> CursorMotion {
            let mark = DrawnMark(
                Placed(.point, target), at: target,
                in: CGRect(x: 0, y: 0, width: 1200, height: 720), style: .morse, scale: 2)
            mark.animateIn(reduceMotion: reduced, from: origin)
            return try #require(mark.companion)
        }
        let origin = CGPoint(x: 180, y: 120)
        let moving = try arrive(origin)
        let trip = try #require(moving.face.animation(forKey: "position") as? CAKeyframeAnimation)
        #expect((trip.values?.first as? NSValue)?.pointValue == origin)
        #expect((trip.values?.last as? NSValue)?.pointValue == moving.plan.face)
        #expect(trip.duration <= 0.3)
        let reach = try #require(moving.tool.animation(forKey: "reach"))
        #expect(reach.beginTime > trip.beginTime + trip.duration)
        let far = try arrive(CGPoint(x: 1150, y: 630))
        #expect(far.face.animation(forKey: "position") == nil)
        let still = try arrive(origin, reduced: true)
        #expect(still.face.animationKeys() == nil)
        #expect(still.tool.animationKeys() == nil)
        #expect(still.face.sublayers?.allSatisfy { $0.animationKeys() == nil } == true)
    }

    @Test("Morse travels with the dot through a full keypad and leaves the key labels readable")
    func keypad() throws {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        for width: CGFloat in [36, 48, 60, 72] {
            for gap: CGFloat in [4, 8, 12] {
                let keys = (0..<12).map { i in
                    CGRect(
                        x: 780 + CGFloat(i % 4) * (width + gap), y: 630 - CGFloat(i / 4) * (width + gap),
                        width: width, height: width)
                }
                var previous: CGPoint?
                for index in [5, 3, 6] {
                    let target = keys[index]
                    let others = keys.filter { $0 != target }
                    let mark = DrawnMark(
                        Placed(.point, target), at: target, in: screen, avoid: others, style: .morse, scale: 2)
                    let motion = try #require(mark.companion)
                    #expect(motion.plan.tool == (index == 3 ? .hand : .compact))
                    mark.animateIn(reduceMotion: false, from: previous)
                    if let previous {
                        let trip = try #require(motion.face.animation(forKey: "position") as? CAKeyframeAnimation)
                        #expect((trip.values?.first as? NSValue)?.pointValue == previous)
                        #expect((trip.values?.last as? NSValue)?.pointValue == motion.plan.face)
                    }
                    previous = motion.plan.face
                    guard motion.plan.tool == .compact else { continue }
                    #expect(motion.tool === motion.face)
                    #expect(motion.face.sublayers?.count == 2)
                    #expect(motion.face.superlayer?.sublayers?.count == 1)
                    let face = motion.plan.face
                    let body = CGRect(x: face.x - 5.6, y: face.y - 5.6, width: 11.2, height: 11.2)
                    #expect(!body.intersects(target))
                    #expect(!others.contains { $0.insetBy(dx: width / 4, dy: width / 4).intersects(body) })
                    #expect(!target.contains(motion.plan.tip))
                }
            }
        }
    }

    @Test("The compact dot points, folds back, and stays still with Reduce Motion")
    func compact() throws {
        let target = CGRect(x: 2, y: 2, width: 38, height: 38)
        let screen = CGRect(x: 0, y: 0, width: 200, height: 160)
        let mark = DrawnMark(Placed(.point, target), at: target, in: screen, avoid: [screen], style: .morse, scale: 2)
        let motion = try #require(mark.companion)
        let face = try #require(motion.face as? CAShapeLayer)
        func bounds(_ t: Double, leaving: Bool = false, reduced: Bool = false) throws -> CGRect {
            mark.pose(at: t, leaving: leaving, reduceMotion: reduced)
            return try #require(face.path).boundingBoxOfPath.offsetBy(dx: face.position.x, dy: face.position.y)
        }
        let dot = try bounds(0)
        let end = try bounds(1)
        #expect(screen.contains(end))
        #expect(end != dot)
        #expect(try bounds(1, leaving: true) == dot)
        #expect(try bounds(0, reduced: true) == end)
        mark.animateIn(reduceMotion: true, from: CGPoint(x: 100, y: 100))
        #expect(face.animationKeys() == nil)
        #expect(mark.root.animation(forKey: "in") != nil)
    }

    @Test("Drag samples move one magnet and a drop settles it without moving its anchor")
    func drag() throws {
        let cursor = DriveCursor()
        defer { cursor.clear() }
        let host = CALayer()
        let screen = CGRect(x: 0, y: 0, width: 800, height: 600)
        func sample(_ x: CGFloat, _ gesture: DriveCursor.Gesture) throws -> CALayer {
            let plan = try #require(
                CursorPlan.choose(
                    for: CGRect(x: x, y: 250, width: 10, height: 10),
                    in: screen, avoiding: [], intent: .carry))
            cursor.draw(plan, on: host, scale: 2, gesture: gesture, reduced: false)
            let layer = try #require(host.sublayers?.first)
            #expect(layer.position == plan.hand)
            return layer
        }
        let first = try sample(90, .drag)
        let next = try sample(95, .drag)
        let drop = try sample(100, .drop)
        #expect(first === next && next === drop)
        #expect(drop.sublayers?.first?.animation(forKey: "transform.scale.y") != nil)
        cursor.clear()
        #expect(host.sublayers?.isEmpty != false)
    }
}
