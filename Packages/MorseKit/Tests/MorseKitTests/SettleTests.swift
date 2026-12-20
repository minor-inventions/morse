import AppKit
import Foundation
import MorseCore
import Synchronization
import Testing

@testable import MorseContext
@testable import MorseDo

/// A clock whose sleeps pass at once, moving its time on.
private final class SkippingClock: Sleeper {
    let elapsed = Mutex(Duration.zero)
    private let start = ContinuousClock.now
    var now: ContinuousClock.Instant { start + elapsed.withLock { $0 } }
    func sleep(for duration: Duration) async throws { elapsed.withLock { $0 += duration } }
}

private func glance(_ level: UInt8) -> Glance { Glance(levels: [UInt8](repeating: level, count: 64 * 40)) }

/// Glances in order, the last one again once they run out; counts how many were taken.
private final class Glances: Sendable {
    let queue: Mutex<[Glance?]>
    let taken = Mutex(0)
    init(_ list: [Glance?]) { queue = Mutex(list) }
    func next() -> Glance? {
        taken.withLock { $0 += 1 }
        return queue.withLock { $0.count > 1 ? $0.removeFirst() : $0.first ?? nil }
    }
}

@Suite struct SettleTests {
    @Test("A page that repaints late is waited for: changed, then still")
    func repaintsLate() async {
        let clock = SkippingClock()
        // As it was, as it was, repainting, the new page, the new page.
        let glances = Glances([glance(0), glance(0), glance(90), glance(200), glance(200)])
        await Settle.wait(from: glance(0), clock: clock) { glances.next() }
        #expect(glances.taken.withLock { $0 } == 5)
        #expect(clock.elapsed.withLock { $0 } == .milliseconds(400))
    }

    @Test("Steps that change nothing that shows wait only the quiet time")
    func nothingShows() async {
        let clock = SkippingClock()
        let glances = Glances([glance(0)])
        await Settle.wait(from: glance(0), clock: clock) { glances.next() }
        #expect(clock.elapsed.withLock { $0 } == Settle.quiet)
    }

    @Test("A screen that never stops changing is looked at after the longest wait")
    func neverStill() async {
        let clock = SkippingClock()
        let flicker = (0..<40).map { glance($0 % 2 == 0 ? 0 : 200) }
        let glances = Glances(flicker)
        await Settle.wait(from: glance(100), clock: clock) { glances.next() }
        #expect(clock.elapsed.withLock { $0 } == Settle.longest)
    }

    @Test("Slow glances don't stretch the longest wait by more than the one under way")
    func slowGlances() async {
        let clock = SkippingClock()
        let flicker = Glances((0..<40).map { glance($0 % 2 == 0 ? 0 : 200) })
        await Settle.wait(from: glance(100), clock: clock) {
            // Each glance takes 70 ms.
            clock.elapsed.withLock { $0 += .milliseconds(70) }
            return flicker.next()
        }
        #expect(clock.elapsed.withLock { $0 } == Settle.longest)
    }

    @Test("The turn's 1280-pixel picture and a 256-pixel capture of the same screen match, at any shape")
    func sizes() throws {
        /// The left half white: one screen, drawn at `width` × `height`.
        func screen(_ width: Int, _ height: Int) throws -> CGImage {
            let context = try #require(
                CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
            return try #require(context.makeImage())
        }
        // A 15-inch MacBook Air's 1440×932, and 1920×1243: their heights once rounded part ways.
        for (big, small) in [((1280, 828), (256, 166)), ((1280, 829), (256, 166))] {
            let turn = try #require(Glance(try screen(big.0, big.1)))
            let now = try #require(Glance(try screen(small.0, small.1)))
            #expect(!now.differs(from: turn), "\(big) and \(small)")
        }
    }

    @Test("A first glance that fails late waits no longer than the longest wait in all")
    func lateFailure() async {
        let clock = SkippingClock()
        await Settle.wait(from: glance(0), clock: clock) {
            clock.elapsed.withLock { $0 += .milliseconds(1400) }
            return nil
        }
        #expect(clock.elapsed.withLock { $0 } == Settle.longest)
    }

    @Test("A caret blinking is not a change")
    func speck() {
        var levels = [UInt8](repeating: 0, count: 64 * 40)
        levels[5] = 255
        #expect(!Glance(levels: levels).differs(from: glance(0)))
        #expect(glance(0).differs(from: glance(200)))
    }

    @Test("After steps ran live, the next look waits for the screen; after a dry run it doesn't")
    func onlyAfterLiveSteps() async throws {
        final class Watching: Observer {
            let settled = Mutex(0)
            func observe() async throws -> Sight { AgentFixtures.observation }
            func settle(after seen: Sight) async { settled.withLock { $0 += 1 } }
        }
        struct Live: CommandExecutor {
            var isLive: Bool { true }
            func perform(_ command: AgentCommand, on observation: Sight) async throws -> String { "ran" }
        }
        let observer = Watching()
        let replies = Mutex(["press cmd+l\n", "press cmd+t\n", "done\n"])
        let planner = ScriptedPlanner { _ in
            let reply = replies.withLock { $0.removeFirst() }
            return AsyncThrowingStream { output in
                output.yield(reply)
                output.finish()
            }
        }
        let run = AgentRun(task: "go", planner: planner, observer: observer, executor: Live(), turns: 3)
        #expect(try await run.run { _ in } == .done(nil))
        #expect(observer.settled.withLock { $0 } == 2)
        let dry = Watching()
        let again = AgentRun(
            task: "go", planner: ScriptedPlanner(pieces: ["press cmd+l\n"]), observer: dry, executor: DryRunExecutor(),
            turns: 2)
        _ = try await again.run { _ in }
        #expect(dry.settled.withLock { $0 } == 0)
    }
}

extension SettleTests {
    @Test("The reference glance samples the window alone and rejects a clipped crop")
    func windowCrop() throws {
        let context = try #require(
            CGContext(
                data: nil, width: 128, height: 80, bitsPerComponent: 8, bytesPerRow: 128,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 80))
        let image = try #require(context.makeImage())
        let jpeg = try #require(NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [:]))
        let left = CGRect(x: 0, y: 0, width: 64, height: 80)
        let window = try #require(Glance(jpeg: jpeg, crop: left))
        #expect(!window.differs(from: glance(255)))
        #expect(Glance(jpeg: jpeg, crop: left.offsetBy(dx: -1, dy: 0)) == nil)
        #expect(Glance(jpeg: jpeg, crop: left.offsetBy(dx: 65, dy: 0)) == nil)
    }

    @Test("The window watch and display fallback share one deadline")
    func sharedBudget() async {
        let clock = SkippingClock()
        let start = clock.now
        clock.elapsed.withLock { $0 = Settle.longest - .milliseconds(40) }
        await Settle.wait(from: glance(0), clock: clock, since: start) { glance(0) }
        #expect(clock.elapsed.withLock { $0 } == Settle.longest)
        let unused = Glances([glance(0)])
        await Settle.wait(from: nil, clock: clock, since: start) { unused.next() }
        #expect(unused.taken.withLock { $0 } == 0)
    }

    @Test("A click outside the window or an open returns to display settling for the whole turn")
    func leavesWindow() {
        let display = CGRect(x: -1000, y: 0, width: 1000, height: 800)
        let geometry = FrameGeometry(pixels: CGSize(width: 500, height: 400), display: display)
        var sight = Sight(app: "Test", picture: .init(jpeg: Data(), geometry: geometry))
        sight.settleWindow = CuaWindowRef(pid: 4, id: 2, bounds: CGRect(x: -900, y: 100, width: 600, height: 500))
        var steps = ReplyTally()
        steps.ran(.click(PixelPoint(100, 100), button: .left, count: 1), live: true, on: sight)
        #expect(steps.settleTarget(sight)?.settleWindow == sight.settleWindow)
        steps.ran(.scroll(at: PixelPoint(450, 100), dx: 0, dy: 1), live: true, on: sight)
        steps.ran(.double(PixelPoint(100, 100)), live: true, on: sight)
        #expect(steps.settleTarget(sight) != nil)
        #expect(steps.settleTarget(sight)?.settleWindow == nil)
        var opened = ReplyTally()
        opened.ran(.open(.app("Test")), live: true, on: sight)
        #expect(opened.settleTarget(sight) != nil)
        #expect(opened.settleTarget(sight)?.settleWindow == nil)
    }

    @Test("Cancellation before settling takes no glances")
    func cancelled() async {
        let unused = Glances([glance(0)])
        await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await Settle.wait(from: nil, clock: SkippingClock()) { unused.next() }
        }.value
        #expect(unused.taken.withLock { $0 } == 0)
    }
}

extension SettleTests {
    @Test("A pause overlaps the pending settle and the next look doesn't wait again")
    func sharedPause() async throws {
        final class Watching: Observer {
            let clock = ManualClock()
            let settles = Mutex(0)
            func observe() async throws -> Sight { AgentFixtures.observation }
            func settle(after seen: Sight) async {
                let first = settles.withLock {
                    $0 += 1
                    return $0 == 1
                }
                if first { try? await clock.sleep(for: .milliseconds(250)) }
            }
        }
        struct Live: CommandExecutor {
            let clock: ManualClock
            var isLive: Bool { true }
            func perform(_ command: AgentCommand, on observation: Sight) async throws -> String {
                if case .wait(let ms) = command { try await clock.sleep(for: .milliseconds(ms)) }
                return "ran"
            }
        }
        let observer = Watching()
        let replies = Mutex(["press cmd+l\nwait 1000\n", "done\n"])
        let planner = ScriptedPlanner { _ in
            AsyncThrowingStream { output in
                output.yield(replies.withLock { $0.removeFirst() })
                output.finish()
            }
        }
        let run = AgentRun(
            task: "go", planner: planner, observer: observer, executor: Live(clock: observer.clock), turns: 2)
        let task = Task { try await run.run { _ in } }
        defer { task.cancel() }
        try await observer.clock.waitForTimers(2)
        observer.clock.advance(by: .milliseconds(250))
        #expect(observer.clock.waiting == 1)
        #expect(planner.asked.withLock { $0.count } == 1)
        observer.clock.advance(by: .milliseconds(750))
        #expect(try await task.value == .done(nil))
        #expect(observer.settles.withLock { $0 } == 1)
        #expect(planner.asked.withLock { $0.count } == 2)
    }

    @Test("Only live input needs settling, and further input after a pause needs its own check")
    func needsSettle() {
        var steps = ReplyTally()
        let sight = AgentFixtures.observation
        steps.ran(.say("looking"), live: true, on: sight)
        steps.ran(.wait(100), live: true, on: sight)
        #expect(steps.settleTarget(sight) == nil)
        steps.ran(.pressControl(2), live: true, on: sight)
        steps.ran(.say("looking"), live: true, on: sight)
        #expect(steps.settleTarget(sight) != nil)
        steps.ran(.wait(300), live: true, on: sight)
        #expect(steps.settleTarget(sight) == nil)
        steps.ran(.type("draft"), live: true, on: sight)
        #expect(steps.settleTarget(sight) != nil)
        #expect(steps.held(.done(nil)) != nil)
    }
}

extension SettleTests {
    @Test("A stalled capture cannot hold up the next observation or Escape", arguments: [true, false])
    func blockedRead(cancel: Bool) async throws {
        let clock = ManualClock()
        let (started, ready) = AsyncStream<Void>.makeStream()
        let (finished, end) = AsyncStream<Bool>.makeStream()
        let blocked = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let result = Task {
            await Settle.bounded(clock: clock) { _ in
                await withCheckedContinuation { continuation in
                    blocked.withLock { $0 = continuation }
                    ready.finish()
                }
                end.yield(Task.isCancelled)
                end.finish()
                return true
            }
        }
        defer { result.cancel() }
        for await _ in started {}
        defer { blocked.withLock { $0?.resume() } }
        try await clock.waitForTimers()
        if cancel {
            result.cancel()
        } else {
            clock.advance(by: Settle.longest)
        }
        #expect(await result.value == nil)
        blocked.withLock {
            $0?.resume()
            $0 = nil
        }
        var events = finished.makeAsyncIterator()
        #expect(await events.next() == true)
    }

    @Test("Normal display fallback and window success both return without waiting out the deadline")
    func fastPath() async {
        for used in [false, true] {
            let result = await Settle.bounded(clock: ManualClock()) { _ in used }
            #expect(result == used)
        }
    }
}

extension SettleTests {
    @Test("A floating selection panel never replaces the focused document for settling")
    func focusedDocument() {
        let frame = CGRect(x: 150, y: 70, width: 656, height: 422)
        let document = CuaWindowRef(pid: 42, id: 1, bounds: frame)
        let panel = CuaWindowRef(pid: 42, id: 2, bounds: CGRect(x: -15, y: 81, width: 280, height: 168))
        let other = CuaWindowRef(pid: 43, id: 3, bounds: frame)
        let duplicate = CuaWindowRef(pid: 42, id: 4, bounds: frame)
        let hidden = CuaWindowRef(pid: 42, id: 5, bounds: frame, isPrivate: true)
        func target(_ windows: [CuaWindowRef]) -> CuaWindowRef? {
            WindowWatch.focused(pid: 42, frame: frame, among: windows)
        }
        let beside = CuaWindowRef(pid: 42, id: 6, bounds: CGRect(x: 0, y: 50, width: 100, height: 100))
        #expect(target([beside, document, panel]) == document)
        #expect(target([panel, document]) == nil)
        #expect(target([other, document]) == nil)
        #expect(target([panel, other]) == nil)
        #expect(target([document, duplicate]) == nil)
        #expect(target([hidden]) == nil)
    }
}

extension SettleTests {
    @Test("Invalidating the first window glance ends capture without a missing-display delay")
    func privateWindow() async {
        let clock = SkippingClock()
        let watch = WindowWatch()
        let stops = Mutex(0)
        let used = await watch.capturing(
            start: { $0(true) },
            stop: { done in
                stops.withLock { $0 += 1 }
                done()
            }
        ) {
            await Settle.wait(from: glance(0), clock: clock, missingDelay: .zero) { nil }
            return false
        }
        #expect(!used)
        #expect(stops.withLock { $0 } == 1)
        #expect(clock.elapsed.withLock { $0 } == .zero)
    }

    @Test("A cancelled watch cannot start capture")
    func cancelledWindow() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await WindowWatch().capturing(
                start: { ready in
                    Issue.record("Started a cancelled capture")
                    ready(false)
                }, stop: { done in done() }
            ) { true }
        }
        #expect(await task.value == false)
    }

    @Test("Cancellation interrupts startup and shuts down a late capture")
    func lateStream() async throws {
        let watch = WindowWatch()
        let (starts, signal) = AsyncStream<@Sendable (Bool) -> Void>.makeStream()
        let stops = Mutex(0)
        let task = Task {
            await watch.capturing(
                start: { signal.yield($0) },
                stop: { done in
                    stops.withLock { $0 += 1 }
                    done()
                }
            ) {
                Issue.record("Cancelled stream sampled a frame")
                return true
            }
        }
        var iterator = starts.makeAsyncIterator()
        let ready = try #require(await iterator.next())
        task.cancel()
        #expect(stops.withLock { $0 } == 1)
        ready(true)
        #expect(await task.value == false)
        #expect(stops.withLock { $0 } == 2)
    }
}
