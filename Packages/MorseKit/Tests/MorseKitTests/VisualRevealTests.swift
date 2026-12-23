import MorseVisuals
import Testing

struct VisualRevealTests {
    @Test func routing() {
        for kind: Scene.Kind? in [.crank, .gears, .assembly, .airfoil, .canvas, .generated, .art, nil] {
            let style = VisualReveal(kind: kind, fresh: true, reduced: false)
            #expect(style == ([.crank, .gears, .assembly].contains(kind) ? .assembly : .focus))
            #expect(VisualReveal(kind: kind, fresh: false, reduced: false) == .immediate)
            #expect(VisualReveal(kind: kind, fresh: true, reduced: true) == .immediate)
        }
    }

    @Test func continuousPlayback() {
        let end = VisualReveal.assembly.duration
        func pose(_ t: Double) -> Double { VisualReveal.Step(elapsed: t).poseTime }
        #expect(pose(0) == pose(0.68))
        #expect(pose(end) == end)
        #expect(abs((end - pose(end - 0.0001)) / 0.0001 - 1) < 0.001)
        #expect(pose(6) == 6)
    }

    @Test func allPartsArrive() {
        let final = VisualReveal.Step.complete
        for count in 2...8 {
            for i in 0..<count {
                let part = final.assemblyPart(index: i, count: count, distanceFromCenter: 100)
                #expect(part.opacity == 1 && part.caption == 1 && part.offset == 0 && part.trace == nil)
            }
        }
        let early = VisualReveal.Step(elapsed: 0.16)
        #expect(early.assemblyPart(index: 0, count: 3, distanceFromCenter: -100).offset < 0)
        #expect(early.gear(index: 0, count: 3).trace != nil)
        #expect(early.gear(index: 2, count: 3).opacity == 0)
        #expect(final.gear(index: 2, count: 3).caption == 1)
    }

    @Test func pistonThenRodThenWheel() {
        for (time, index) in [(0.16, 2), (0.41, 1), (0.71, 0)] {
            let frame = VisualReveal.Step(elapsed: time)
            #expect((0...3).filter { frame.crank($0).trace != nil } == [index])
            let part = frame.crank(index)
            #expect(part.opacity > part.caption)
            #expect(VisualReveal.Step.complete.crank(index).caption == 1)
        }
    }
}
