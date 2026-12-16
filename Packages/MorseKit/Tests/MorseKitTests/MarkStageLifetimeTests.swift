import Foundation
import Testing

@testable import MorseCore
@testable import MorseOverlay

/// How long marks stay: the window resized under them, scrolled past, or done showing.
extension MarkStageTests {
    final class Count {
        var value = 0
    }

    @Test("Done once the marks have left after speaking, not during the linger")
    func doneAfterLinger() async throws {
        let canvas = FakeCanvas()
        let stage = stage(canvas)
        let done = Count()
        stage.onDone = { done.value += 1 }
        stage.show([.draw(Self.a)])
        stage.finish()
        try await clock.waitForTimers(2)  // the window check and the linger
        clock.advance(by: .milliseconds(59))
        try await clock.waitForTimers(2)
        #expect(done.value == 0)
        clock.advance(by: .milliseconds(1))
        try await waitForDrawing { done.value > 0 }
        #expect(done.value == 1)
    }

    @Test("Done at once when stopped, taken away, or nothing was up when speaking ended")
    func doneWhenNothingCanShow() {
        for end in 0..<3 {
            let stage = stage(FakeCanvas())
            let done = Count()
            stage.onDone = { done.value += 1 }
            if end > 0 { stage.show([.draw(Self.a)]) }
            #expect(done.value == 0)
            switch end {
            case 0: stage.finish()
            case 1: stage.end()
            default: stage.invalidate()
            }
            stage.clear()
            #expect(done.value == 1)
        }
    }

    @Test("A sentence whose marks can't be found clears them, but later marks are still watched")
    func clearMidAnswer() {
        let stage = stage(FakeCanvas())
        let done = Count()
        stage.onDone = { done.value += 1 }
        stage.show([.draw(Self.a)])
        stage.clear()
        #expect(done.value == 0)
        stage.show([.draw(Self.a)])
        #expect(!stage.shown.isEmpty)
        stage.invalidate()
        #expect(stage.shown.isEmpty)
        #expect(done.value == 1)
    }

    @Test("A gradual resize still invalidates a mark placed on the original window")
    func gradualResize() async throws {
        let canvas = FakeCanvas()
        let world = World()
        let stage = stage(canvas, world)
        stage.show([.draw(Self.a)])
        world.window?.origin.x += 10
        world.window?.size.width += 2
        try await windowCheck()
        try await waitForDrawing { canvas.calls.count == 2 }
        try #require(stage.shown.first?.rect == Self.a.rect.offsetBy(dx: 10, dy: 0))
        world.window?.size.width += 2
        try await windowCheck()
        try await waitForDrawing { stage.shown.isEmpty }
    }

    @Test("An ordinary mark also clears on resize and never reappears after scrolling")
    func ordinaryMark() async throws {
        let canvas = FakeCanvas()
        let world = World()
        let stage = stage(canvas, world)
        stage.show([.draw(Self.a)])
        world.window = Self.window.insetBy(dx: 40, dy: 40)
        try await windowCheck()
        try await waitForDrawing { stage.shown.isEmpty }
        world.window = Self.window
        stage.show([.draw(Self.b)])
        stage.invalidate()
        stage.show([.draw(Self.a)])
        #expect(stage.shown.isEmpty)
    }

    /// Runs the stage's next window check (every 20 ms in these tests) on the test's clock.
    func windowCheck() async throws {
        try await clock.waitForTimers(1)
        clock.advance(by: .milliseconds(20))
    }
}
