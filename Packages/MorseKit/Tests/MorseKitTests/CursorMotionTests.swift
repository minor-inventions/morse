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
        let finger = try #require(mark.finger)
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
        #expect(try contour(0, reduced: true).boundingBoxOfPath == final.boundingBoxOfPath)
    }
}
