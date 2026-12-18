import AppKit
import MorseContext
import Synchronization
import Testing

@testable import MorseCore
@testable import MorseOverlay

/// Records what it was told to draw.
@MainActor
final class FakeCanvas: Canvas {
    enum Call: Equatable {
        case draw([Placed])
        case fade, clear
    }
    var calls: [Call] = []
    func draw(_ marks: [Placed]) { calls.append(.draw(marks)) }
    func fade() { calls.append(.fade) }
    func clear() { calls.append(.clear) }
}

/// When marks appear and go.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct MarkStageTests {
    static let window = CGRect(x: 0, y: 0, width: 800, height: 600)
    static let a = Placed(.circle, CGRect(x: 10, y: 10, width: 40, height: 20))
    static let b = Placed(.point, CGRect(x: 100, y: 10, width: 40, height: 20))

    final class World {
        var window: CGRect? = CGRect(x: 0, y: 0, width: 800, height: 600)
        var allowed = true
    }

    /// Its linger and window checks run on `clock`, which only the test moves.
    let clock = ManualClock()

    func stage(_ canvas: FakeCanvas, _ world: World = World(), linger: Duration = .milliseconds(60)) -> MarkStage {
        Self.stage(canvas, world, linger: linger, clock: clock)
    }

    static func stage(
        _ canvas: FakeCanvas, _ world: World = World(), linger: Duration = .milliseconds(60), clock: ManualClock
    ) -> MarkStage {
        MarkStage(
            canvas: canvas, window: Self.window, windowNow: { world.window }, allowed: { world.allowed },
            linger: linger, check: .milliseconds(20), sleeper: clock)
    }

    @Test("One mark per sentence, and a new one replaces the last")
    func onePerSentence() {
        let canvas = FakeCanvas()
        let stage = stage(canvas)
        stage.show([.draw(Self.a), .draw(Self.b)])
        stage.show([])
        stage.show([.draw(Self.b)])
        #expect(canvas.calls == [.draw([Self.a]), .draw([Self.b])])
        #expect(stage.shown == [Self.b])
    }

    @Test("A Guide handoff is continuous only while its window stays in place")
    func stationary() {
        let canvas = FakeCanvas()
        let world = World()
        let stage = stage(canvas, world)
        defer { stage.end() }
        var first = Self.a
        var second = Self.b
        first.assisted = true
        second.assisted = true
        stage.show([.draw(first)])
        stage.show([.draw(second)])
        world.window = Self.window.offsetBy(dx: 50, dy: 0)
        stage.show([.draw(first)])
        var moved = first
        moved.rect = first.rect.offsetBy(dx: 50, dy: 0)
        #expect(canvas.calls == [.draw([first]), .draw([second]), .clear, .draw([moved])])
    }

    @Test("All marks leave 3 s after speaking ends, not before")
    func lingerThenFade() async throws {
        #expect(MarkMotion.linger == .seconds(3))
        let canvas = FakeCanvas()
        let stage = stage(canvas, linger: .milliseconds(150))
        stage.show([.draw(Self.a)])
        stage.finish()
        try await clock.waitForTimers(2)  // the window check and the linger
        clock.advance(by: .milliseconds(149))
        // The window check ran and is waiting again; the linger isn't over.
        try await clock.waitForTimers(2)
        #expect(canvas.calls == [.draw([Self.a])])
        clock.advance(by: .milliseconds(1))
        try await waitForDrawing { canvas.calls.count > 1 }
        #expect(canvas.calls == [.draw([Self.a]), .fade])
        #expect(stage.shown.isEmpty)
    }

    @Test("A mark that arrives just after speaking ended still leaves on time")
    func lateMark() async throws {
        let canvas = FakeCanvas()
        let stage = stage(canvas)
        stage.finish()
        stage.show([.draw(Self.a)])
        try await clock.waitForTimers(2)  // the window check and the linger
        clock.advance(by: .milliseconds(60))
        try await waitForDrawing { canvas.calls.count > 1 }
        #expect(canvas.calls == [.draw([Self.a]), .fade])
    }

    @Test("Stopping clears at once, and the pending fade never fires")
    func stop() async throws {
        let canvas = FakeCanvas()
        let stage = stage(canvas)
        stage.show([.draw(Self.a)])
        stage.finish()
        try await clock.waitForTimers(2)  // the window check and the linger
        stage.clear()
        #expect(canvas.calls == [.draw([Self.a]), .clear])
        // Both timers were cancelled, so nothing is left to fire, however long it's been.
        #expect(clock.waiting == 0)
        clock.advance(by: .seconds(10))
        #expect(canvas.calls == [.draw([Self.a]), .clear])
    }

    @Test("[[clear]] takes the marks away")
    func clearMark() {
        let canvas = FakeCanvas()
        let stage = stage(canvas)
        stage.show([.draw(Self.a)])
        stage.show([.clear])
        #expect(canvas.calls == [.draw([Self.a]), .fade])
    }

    @Test("Marks follow a moved window; a resized or closed one gets none")
    func windowMoved() {
        let canvas = FakeCanvas()
        let world = World()
        let stage = stage(canvas, world)
        world.window = Self.window.offsetBy(dx: 50, dy: 20)
        stage.show([.draw(Self.a)])
        #expect(canvas.calls == [.draw([Placed(.circle, Self.a.rect.offsetBy(dx: 50, dy: 20))])])
        world.window = CGRect(x: 0, y: 0, width: 1000, height: 600)
        stage.show([.draw(Self.b)])
        world.window = nil
        stage.show([.draw(Self.b)])
        #expect(canvas.calls.last == .clear)
    }

    @Test("A mark already up goes as soon as a password or another app comes to the front")
    func passwordWhileShown() async throws {
        let canvas = FakeCanvas()
        let world = World()
        let stage = stage(canvas, world)
        stage.show([.draw(Self.a)])
        world.allowed = false
        try await clock.waitForTimers(1)  // the window check
        clock.advance(by: .milliseconds(20))
        try await waitForDrawing { canvas.calls.count > 1 }
        #expect(canvas.calls == [.draw([Self.a]), .clear])
    }

    @Test("After speaking ends, a mark that can't be drawn doesn't keep the last one up")
    func noStuckMark() async throws {
        let canvas = FakeCanvas()
        let world = World()
        let stage = stage(canvas, world)
        stage.show([.draw(Self.a)])
        stage.finish()
        try await clock.waitForTimers(2)  // the window check and the linger
        world.window = nil
        stage.show([.draw(Self.b)])
        // Both timers were cancelled: nothing is left to fire.
        #expect(clock.waiting == 0)
        clock.advance(by: .seconds(10))
        #expect(canvas.calls == [.draw([Self.a]), .clear])
    }

    @Test("When a password comes to the front, everything clears and nothing more is drawn")
    func passwordCameUp() {
        let canvas = FakeCanvas()
        let world = World()
        let stage = stage(canvas, world)
        stage.show([.draw(Self.a)])
        world.allowed = false
        stage.show([.draw(Self.b)])
        #expect(canvas.calls == [.draw([Self.a]), .clear])
    }
}

/// Waits for `condition`, polling, up to `waitMilliseconds`.
@MainActor func waitForDrawing(
    waitMilliseconds: Int = 2500, at location: SourceLocation = #_sourceLocation, _ condition: @MainActor () -> Bool
) async throws {
    for _ in 0..<(waitMilliseconds / 5) {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(5))  // timing-ok: polls for a condition, capped
    }
    #expect(condition(), "Timed out waiting for the drawing", sourceLocation: location)
}
