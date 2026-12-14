import Foundation
import Testing

@testable import MorseOverlay

@Suite struct DiagramPlacementTests {
    private let size = CGSize(width: 744, height: 520)

    @Test("A mark below a short comparison leaves the visible diagram and the code beside it still")
    func belowComparison() {
        let area = CGRect(x: 20, y: 20, width: 920, height: 560)
        let source = CGRect(x: 101, y: 359, width: 157, height: 16)
        let result = CGRect(x: 89, y: 127, width: 196, height: 19)
        let current = DiagramPlacement.frame(size: size, in: area, avoiding: source)
        let next = DiagramPlacement.frame(size: size, in: area, avoiding: result, current: current, height: 290)
        #expect(next == current)
        #expect(next.minX > source.maxX)
        let grown = DiagramPlacement.frame(size: size, in: area, avoiding: result, current: next, height: 520)
        let guide = DiagramPlacement.controls(size: CGSize(width: 470, height: 40), in: area, avoiding: result)
        #expect(!grown.intersects(guide))
        #expect(!grown.intersects(result))
    }

    @Test("A full-height diagram clears the guide even when the target pushes it down")
    func aboveGuide() {
        let area = CGRect(x: -1280, y: 23, width: 1280, height: 760)
        let target = CGRect(x: area.minX + 288, y: area.minY + 600, width: 64, height: 24)
        let controls = CGRect(x: area.midX - 235, y: area.minY + 68, width: 470, height: 40)
        let frame = DiagramPlacement.frame(size: size, in: area, avoiding: target)
        #expect(!frame.intersects(controls.insetBy(dx: -8, dy: -8)))
        #expect(!frame.intersects(target))
        #expect(area.contains(frame))
    }

    @Test("The user can click a marked control at the bottom of a short window")
    func lowTarget() {
        let area = CGRect(x: -1024, y: 54, width: 1024, height: 600)
        let button = CGRect(x: area.midX - 70, y: area.minY + 74, width: 140, height: 30)
        let controls = DiagramPlacement.controls(size: CGSize(width: 470, height: 40), in: area, avoiding: button)
        let before = DiagramPlacement.frame(size: size, in: area, avoiding: nil)
        let after = DiagramPlacement.frame(size: size, in: area, avoiding: button, current: before)
        #expect(area.contains(controls))
        #expect(area.contains(after))
        #expect(!controls.intersects(button.insetBy(dx: -8, dy: -8)))
        #expect(!controls.intersects(after.insetBy(dx: -8, dy: -8)))
        #expect(after.width > size.width * 0.8)
    }

    @Test("The strip fits beside a tall marked column without covering the picture")
    func tallTarget() {
        let area = CGRect(x: 0, y: 0, width: 1440, height: 835)
        let column = CGRect(x: 620, y: 50, width: 144, height: 660)
        let controls = DiagramPlacement.controls(size: CGSize(width: 470, height: 40), in: area, avoiding: column)
        let picture = DiagramPlacement.frame(size: size, in: area, avoiding: column)
        #expect(area.contains(controls))
        #expect(!controls.intersects(column.insetBy(dx: -8, dy: -8)))
        #expect(!controls.intersects(picture.insetBy(dx: -8, dy: -8)))
    }

    @Test("Keep the explanation still when the source is clear")
    func clear() {
        let area = CGRect(x: -1440, y: 54, width: 1440, height: 850)
        let frame = CGRect(x: -1068, y: 255, width: 744, height: 520)
        let mark = CGRect(x: -120, y: 435, width: 80, height: 38)
        #expect(DiagramPlacement.frame(size: size, in: area, avoiding: mark, current: frame) == frame)
    }

    @Test("A central target stays visible on a laptop and on a display left of the laptop", arguments: [0, -1280])
    func center(x: Int) {
        let area = CGRect(x: x, y: 23, width: 1280, height: 760)
        let mark = CGRect(x: area.midX - 28, y: area.midY, width: 56, height: 24)
        let result = DiagramPlacement.frame(size: size, in: area, avoiding: mark)
        #expect(area.contains(result))
        #expect(!result.intersects(mark.insetBy(dx: -12, dy: -12)))
        #expect(result.width > 520)
        #expect(abs(result.width / result.height - 744.0 / 520.0) < 0.001)
    }

    @Test("A smaller display keeps the center of a chart visible too")
    func compact() {
        let area = CGRect(x: 0, y: 0, width: 1024, height: 680)
        let target = CGRect(x: 475, y: 322, width: 80, height: 40)
        let frame = DiagramPlacement.frame(size: size, in: area, avoiding: target)
        #expect(!frame.intersects(target))
        #expect(frame.width > 400)
    }

    @Test("Use the full-size panel if it fits beside the target")
    func roomy() {
        let area = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let mark = CGRect(x: 910, y: 444, width: 100, height: 44)
        let frame = DiagramPlacement.frame(size: size, in: area, avoiding: mark)
        #expect(frame.size == size)
        #expect(!frame.intersects(mark))
        #expect(area.contains(frame))
    }
}
