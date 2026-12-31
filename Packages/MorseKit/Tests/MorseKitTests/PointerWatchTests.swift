import CoreGraphics
import Foundation
import Testing

@testable import MorseShell

@Suite("Following the pointer: every move near Morse, a look now and then far away")
struct PointerWatchTests {
    static let laptop = PillHousing(PillPlaceTests.laptop)
    static let pill = CGRect(x: 506, y: 10, width: 500, height: 170)
    static let far = CGPoint(x: 756, y: 420)

    /// `PillPanel` and macOS around a watch: moves arrive only while listening, looks come 60 times
    /// a second, and Morse acts on where the pointer was the last time it heard or looked.
    struct Mac {
        let areas: [CGRect]
        var watch = PointerWatch()
        var listening = true, pointer = PointerWatchTests.far, now = 0.0
        var acted: [CGPoint] = [], heard = 0, listens = 0
        /// The first moves after listening starts never arrive.
        var deaf = 0.0
        private var nextLook: Double?, hearsFrom = 0.0

        init(_ areas: [CGRect]) { self.areas = areas }

        var looking: Bool { nextLook != nil }
        var known: CGPoint { acted.last ?? PointerWatchTests.far }

        mutating func wait(_ seconds: Double) {
            let end = now + seconds
            while let look = nextLook, look <= end {
                now = look
                nextLook = look + 1 / PointerWatch.rate
                let result = watch.look(pointer, near: areas, at: now)
                switch result.next {
                case .look: break
                case .listen: (listening, hearsFrom, listens) = (true, now + deaf, listens + 1)
                case .stop: nextLook = nil
                }
                if result.moved { acted.append(pointer) }
            }
            now = end
        }

        mutating func move(to point: CGPoint) {
            pointer = point
            guard listening, now >= hearsFrom else { return }
            heard += 1
            if watch.heard(point, near: areas, at: now) {
                listening = false
                nextLook = nextLook ?? now + 1 / PointerWatch.rate
            }
            acted.append(point)
        }

        /// In a straight line, a move every 4 ms.
        mutating func glide(to end: CGPoint, over seconds: Double) {
            let start = pointer, steps = max(1, Int(seconds / 0.004))
            for step in 1...steps {
                wait(0.004)
                let part = CGFloat(step) / CGFloat(steps)
                move(to: CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part))
            }
        }
    }

    @Test("Far away it stops hearing moves, looks until the pointer rests, listens again and starts over")
    func cycle() {
        var mac = Mac([Self.laptop.reach])
        for round in 1...2 {
            mac.glide(to: CGPoint(x: 700 + 10 * round, y: 400), over: 0.4)
            #expect(!mac.listening && mac.looking)
            #expect(mac.heard == round)
            #expect(mac.known.x > 690)
            mac.wait(PointerWatch.quiet - 0.05)
            #expect(!mac.listening)
            mac.wait(0.1)
            #expect(mac.listening && mac.looking)
            mac.wait(0.2)
            #expect(mac.listening && !mac.looking)
            #expect(mac.listens == round && mac.known == mac.pointer)
        }
    }

    @Test(
        "A last move while listening starts again isn't lost, whether the pointer rested or came near",
        arguments: [false, true])
    func handoff(near: Bool) {
        var mac = Mac([Self.laptop.reach])
        mac.deaf = 0.03
        mac.glide(to: near ? CGPoint(x: 756, y: 640) : CGPoint(x: 700, y: 400), over: 0.2)
        while !mac.listening { mac.wait(0.001) }
        mac.wait(0.005)
        let end = CGPoint(x: mac.pointer.x + 3, y: mac.pointer.y)
        let heard = mac.heard
        mac.move(to: end)
        #expect(mac.heard == heard)
        mac.wait(0.3)
        #expect(mac.known == end && mac.listening && !mac.looking)
    }

    @Test("A quick diagonal through the corner below the camera brings him out before it reaches his strip")
    func diagonal() {
        var mac = Mac([Self.laptop.reach])
        mac.move(to: CGPoint(x: 756, y: 400))
        mac.glide(to: CGPoint(x: 830, y: 800), over: 0.12)
        for point in [(840, 868), (845, 874), (865, 900), (880, 960)] {
            mac.wait(0.004)
            mac.move(to: CGPoint(x: point.0, y: point.1))
        }
        mac.wait(0.2)
        var out = false
        for point in mac.acted { out = Self.laptop.isNear(point, already: out) }
        #expect(out)
        #expect(Self.laptop.presented(fullScreen: false, out: out).restingArea.contains(mac.known))
    }

    @Test("A press right after crossing an edge goes to the right app, in and out", arguments: [true, false])
    func press(notch: Bool) {
        let area =
            notch ? Self.laptop.presented(fullScreen: false).restingArea : CGRect(x: 706, y: 34, width: 100, height: 30)
        let edge = notch ? area.minY : area.maxY, inward: CGFloat = notch ? 1 : -1
        // Wherever the crossing falls between two looks.
        for late in stride(from: 0.0, to: 0.017, by: 0.001) {
            var mac = Mac([notch ? Self.laptop.reach : Self.pill])
            mac.glide(to: CGPoint(x: 756, y: edge - inward * 3), over: 0.25)
            mac.wait(late)
            mac.move(to: CGPoint(x: 756, y: edge + inward * 3))
            mac.wait(0.0005)
            #expect(area.contains(mac.pointer) && area.contains(mac.known), "in, \(late)")
            mac.wait(late)
            mac.move(to: CGPoint(x: 756, y: edge - inward * 3))
            mac.wait(0.0005)
            #expect(!area.contains(mac.pointer) && !area.contains(mac.known), "out, \(late)")
        }
    }

    @Test("The band is wider than a fast pointer travels between two looks, and its edge doesn't flip back and forth")
    func band() {
        #expect(PointerWatch.band * PointerWatch.rate >= 12_000)
        let edge = Self.laptop.reach.minY - PointerWatch.band
        var mac = Mac([Self.laptop.reach])
        mac.glide(to: CGPoint(x: 756, y: edge + 5), over: 0.2)
        for _ in 1...20 {
            mac.glide(to: CGPoint(x: 756, y: edge - 10), over: 0.05)
            mac.glide(to: CGPoint(x: 756, y: edge + 5), over: 0.05)
        }
        #expect(mac.listening && mac.listens == 1)
    }
}
