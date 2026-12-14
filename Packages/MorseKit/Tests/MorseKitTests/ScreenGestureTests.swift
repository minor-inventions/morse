import Foundation
import Testing

@testable import MorseCore

@Suite struct ScreenGestureTests {
    @Test("A circle after moving to the target picks the inside, in either direction", arguments: [-1.0, 1.0])
    func loop(direction: Double) throws {
        var gesture = ScreenGesture()
        gesture.add(CGPoint(x: 50, y: 40))
        for index in 0...32 {
            let angle = direction * Double(index) * .pi / 16
            gesture.add(CGPoint(x: -300 + 68 * cos(angle), y: 140 + 32 * sin(angle)))
        }
        guard case .circle(let area) = gesture.focus else { Issue.record("Missed a closed loop"); return }
        #expect(abs(area.midX + 300) < 4 && abs(area.midY - 140) < 4)
        #expect(area.width > 125 && area.height > 60)
    }

    @Test("Passing over a line twice never becomes a circle")
    func noLoop() {
        var gesture = ScreenGesture()
        for i in (0...40) + (0...40).reversed() {
            gesture.add(CGPoint(x: i * 4, y: i * 5))
        }
        #expect(gesture.focus == .point(.zero))
    }

    @Test("Crossing the approach halfway around a target doesn't select a smaller loop")
    func crossApproach() {
        func point(_ index: Int) -> CGPoint {
            let angle = 3 * Double.pi / 4 + Double(index) * .pi / 16
            return CGPoint(x: 200 + 72 * cos(angle), y: 170 + 40 * sin(angle))
        }
        var gesture = ScreenGesture()
        let start = point(0)
        for i in (0...12).reversed() {
            let distance = Double(i) / 12
            gesture.add(CGPoint(x: start.x + 230 * distance, y: start.y - 95 * distance))
        }
        for i in 1...16 { gesture.add(point(i)) }
        #expect(gesture.focus == .point(point(16)))
        for i in 17...32 { gesture.add(point(i)) }
        let target = CGRect(x: 128, y: 130, width: 144, height: 80)
        #expect(gesture.focus == .circle(target))
        #expect(gesture.preview == nil)
        gesture.add(point(32))
        #expect(gesture.preview == target)
        gesture.add(CGPoint(x: 400, y: 100))
        #expect(gesture.preview == nil)
    }
}
