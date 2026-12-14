import Foundation
import Testing

@testable import MorseOverlay

@Suite struct DiagramPlacementTests {
    private let size = CGSize(width: 744, height: 520)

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
