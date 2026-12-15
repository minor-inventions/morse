import AppKit
import Synchronization
import Testing

@testable import MorseAgent
@testable import MorseCore
@testable import MorseLocator
@testable import MorseModels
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

/// When marks appear and go (docs/adr/0028-morse-draws-on-the-screen-in-a-click-through-ove.md).
@MainActor
@Suite(.timeLimit(.minutes(1))) struct MarkStageTests {
    static let window = CGRect(x: 0, y: 0, width: 800, height: 600)
    static let a = Placed(.circle, CGRect(x: 10, y: 10, width: 40, height: 20))
    static let b = Placed(.point, CGRect(x: 100, y: 10, width: 40, height: 20))

    final class World {
        var window: CGRect? = CGRect(x: 0, y: 0, width: 800, height: 600)
        var allowed = true
    }

    /// Its linger and window checks run on `clock`, which only the test moves (ADR 0076).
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

/// A drawing stage that records what the turn told it, in order.
@MainActor
final class FakeDrawing: Drawing {
    enum Call: Equatable {
        case show([Placement.Result])
        case finish, clear
    }
    var calls: [Call] = []
    func show(_ marks: [Placement.Result]) { calls.append(.show(marks)) }
    func finish() { calls.append(.finish) }
    func clear() { calls.append(.clear) }
}

/// The turn ties each sentence's marks to the moment that sentence starts playing.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct DrawingTurnTests {
    static let screen = Screen(
        app: "Pages", window: CGRect(x: 0, y: 0, width: 800, height: 600),
        elements: [
            Screen.Element(id: 1, role: "Button", label: "Share", frame: CGRect(x: 700, y: 10, width: 60, height: 24)),
            Screen.Element(
                id: 2, role: "MenuButton", label: "File", frame: CGRect(x: 10, y: 10, width: 40, height: 20)),
        ])

    @Test("Each sentence's mark is drawn when that sentence starts, never sooner; the voice hears no markup")
    func markPerSentence() async throws {
        let drawing = FakeDrawing()
        let ears = Ears()
        let output = Queue()
        let turn = AssistantTurn(
            assistant: Writer(pieces: [
                "Open the [[circle 2]]File menu. Then click ", "[[point 1]]Share. That's ", "all [[point 99]].",
            ]),
            voice: ears, output: output, provider: "Fake", drawing: drawing)
        let running = Task { await turn.run(Question(text: "How do I share this?", screen: Self.screen)) }
        try await waitForDrawing { drawing.calls.count == 1 }
        // The first sentence is playing: only its mark is up, though all are queued.
        try await waitForDrawing { ears.said.withLock { $0 }.count == 3 }
        #expect(drawing.calls == [.show([.draw(Placed(.circle, CGRect(x: 10, y: 10, width: 40, height: 20)))])])
        output.next()
        try await waitForDrawing { drawing.calls.count == 2 }
        #expect(drawing.calls.last == .show([.draw(Placed(.point, CGRect(x: 700, y: 10, width: 60, height: 24)))]))
        output.next()
        let answer = await running.value
        try await waitForDrawing { drawing.calls.last == .finish }
        // The missing target clears the previous highlight rather than leaving it on Share.
        #expect(drawing.calls.suffix(2) == [.clear, .finish])
        #expect(ears.said.withLock { $0 } == ["Open the File menu.", "Then click Share.", "That's all."])
        #expect(answer.text == "Open the File menu. Then click Share. That's all.")
        #expect(answer.marks == 2 && answer.droppedMarks == 1)
    }

    @Test("Stopping mid-answer clears the marks at once, and none come after")
    func stopClears() async throws {
        let drawing = FakeDrawing()
        let output = Queue(holds: true)
        let turn = AssistantTurn(
            assistant: Writer(
                pieces: ["It's [[circle 2]]File. ", "Then [[point 1]]Share. ", "And more."], gap: .milliseconds(80)),
            voice: Ears(), output: output, provider: "Fake", drawing: drawing)
        let running = Task { await turn.run(Question(text: "Where?", screen: Self.screen)) }
        try await waitForDrawing { !drawing.calls.isEmpty }
        running.cancel()
        let answer = await running.value
        #expect(answer.stopped)
        output.next()
        try await waitForDrawing { drawing.calls.contains(.clear) }
        try await Task.sleep(for: .milliseconds(300))  // timing-ok: absence check, can't fail falsely
        #expect(drawing.calls.last == .clear)
        #expect(!drawing.calls.contains(.finish))
    }

    @Test("A mark written after the last word waits for what's queued to play, never jumping ahead")
    func trailingMarkInOrder() async throws {
        let drawing = FakeDrawing()
        let output = Queue()
        let ears = Ears()
        let turn = AssistantTurn(
            assistant: Writer(pieces: ["Open the menu. ", "Then choose Export. [[circle 2]]"]), voice: ears,
            output: output, provider: "Fake", drawing: drawing)
        let running = Task { await turn.run(Question(text: "How?", screen: Self.screen)) }
        // Both sentences, and so the trailing mark, have been read: still nothing drawn.
        try await waitForDrawing { ears.said.withLock { $0 }.count == 2 }
        #expect(drawing.calls.isEmpty)
        output.next()
        try await Task.sleep(for: .milliseconds(50))  // timing-ok: absence check, can't fail falsely
        #expect(drawing.calls.isEmpty)
        output.next()
        _ = await running.value
        try await waitForDrawing { drawing.calls.last == .finish }
        #expect(drawing.calls.first == .show([.draw(Placed(.circle, CGRect(x: 10, y: 10, width: 40, height: 20)))]))
    }

    /// Finds anything, after `delay`. Nothing races it: the sentence plays until the test says.
    struct SlowResolver: Resolver {
        let delay: Duration
        func locate(_ reference: Reference, in scene: MorseLocator.Scene) async -> Located? {
            try? await Task.sleep(for: delay)  // timing-ok: a lookup that takes a while; nothing races it
            return Located(CGRect(x: 10, y: 10, width: 40, height: 20), confidence: 1, resolver: "slow")
        }
    }

    /// Finds the thing only once the test opens the gate: "too late" by order, not by clock.
    final class Gate: Sendable { let isOpen = Mutex(false) }
    struct GatedResolver: Resolver {
        let gate: Gate
        func locate(_ reference: Reference, in scene: MorseLocator.Scene) async -> Located? {
            while !gate.isOpen.withLock({ $0 }) {
                try? await Task.sleep(for: .milliseconds(5))  // timing-ok: polls for the gate
            }
            return Located(CGRect(x: 10, y: 10, width: 40, height: 20), confidence: 1, resolver: "gated")
        }
    }

    @Test("A mark found a moment after its sentence started is still drawn, while that sentence plays")
    func lateButInTime() async throws {
        let drawing = FakeDrawing()
        let output = Queue()
        let turn = AssistantTurn(
            assistant: Writer(pieces: [#"Open the [[circle "File menu"]]File menu. Then Share."#]), voice: Ears(),
            output: output, provider: "Fake", drawing: drawing,
            locator: Locator(resolvers: [SlowResolver(delay: .milliseconds(150))], threshold: 0.7))
        let running = Task { await turn.run(Question(text: "Where?", screen: Self.screen)) }
        try await waitForDrawing { drawing.calls.count == 1 }
        #expect(drawing.calls == [.show([.draw(Placed(.circle, CGRect(x: 10, y: 10, width: 40, height: 20)))])])
        output.next()
        output.next()
        let answer = await running.value
        #expect(answer.marks == 1 && answer.droppedMarks == 0)
    }

    @Test("A mark found after its sentence is over is dropped, and the voice never waited for it")
    func tooLate() async throws {
        let drawing = FakeDrawing()
        let output = Queue()
        let ears = Ears()
        let gate = Gate()
        let turn = AssistantTurn(
            assistant: Writer(pieces: [#"Open the [[circle "File menu"]]File menu. Then Share."#]), voice: ears,
            output: output, provider: "Fake", drawing: drawing,
            locator: Locator(resolvers: [GatedResolver(gate: gate)], threshold: 0.7))
        let running = Task { await turn.run(Question(text: "Where?", screen: Self.screen)) }
        // Both sentences go to the voice without waiting for the mark (waited for, not slept
        // for: a fixed sleep failed on a busy Mac).
        try await waitForDrawing { ears.said.withLock { $0 }.count == 2 }
        #expect(ears.said.withLock { $0 } == ["Open the File menu.", "Then Share."])
        output.next()
        output.next()
        // Found only now, after both sentences played (a fixed 400 ms lookup lost this race
        // on GitHub's slower virtual Macs). The turn waits for the lookup before it ends.
        gate.isOpen.withLock { $0 = true }
        let answer = await running.value
        #expect(!drawing.calls.contains { if case .show = $0 { true } else { false } })
        #expect(answer.marks == 0 && answer.droppedMarks == 1)
    }

    @Test("Nothing sure enough: nothing drawn")
    func notSure() async throws {
        let drawing = FakeDrawing()
        let output = Queue()
        let ears = Ears()
        let turn = AssistantTurn(
            assistant: Writer(pieces: [#"It's the [[circle "Print button"]]Print button."#]), voice: ears,
            output: output, provider: "Fake", drawing: drawing)
        let running = Task { await turn.run(Question(text: "Where?", screen: Self.screen)) }
        try await waitForDrawing { !ears.said.withLock { $0 }.isEmpty }
        output.next()
        let answer = await running.value
        #expect(!drawing.calls.contains { if case .show = $0 { true } else { false } })
        #expect(answer.droppedMarks == 1)
    }

    @Test("With no screen, marks are dropped and still never spoken")
    func noScreen() async {
        let drawing = FakeDrawing()
        let ears = Ears()
        let turn = AssistantTurn(
            assistant: Writer(pieces: ["Click [[circle 2]]File."]), voice: ears, output: Queue(), provider: "Fake",
            drawing: drawing)
        let answer = await turn.run(Question(text: "Where?"))
        #expect(ears.said.withLock { $0 } == ["Click File."])
        #expect(answer.marks == 0 && answer.droppedMarks == 1)
    }
}
