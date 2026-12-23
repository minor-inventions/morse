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
        let final = VisualReveal.Step(elapsed: VisualReveal.assembly.duration)
        for count in 2...8 {
            var previous = -1.0
            for i in 0..<count {
                let start = final.arrival(index: i, count: count)
                #expect(start > previous)
                #expect(final.progress(start, start + 0.42) == 1)
                #expect(VisualReveal.Step(elapsed: 0).progress(start, start + 0.42) == 0)
                previous = start
            }
        }
    }
}
